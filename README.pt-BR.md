[English](README.md) | [Português (Brasil)](README.pt-BR.md)

# Sobre o Skeleton SoftDelete

O Skeleton SoftDelete ajuda no tratamento de dados excluídos em sua aplicação:
um `DELETE` feito pelo seu schema não apaga a linha, apenas preenche a coluna
`deleted_at`. Toda a técnica se baseia em uma view, uma trigger e uma função
criadas diretamente no PostgreSQL.

Requer PostgreSQL e Ecto SQL 3.x.

# Funcionamento

Para uma tabela `users`:

| Objeto no PostgreSQL              | Papel                                                         |
|-----------------------------------|---------------------------------------------------------------|
| Coluna `users.deleted_at`         | `NULL` = registro ativo; preenchida = excluído                |
| Função `public.soft_delete()`     | Faz o `UPDATE` de `deleted_at` (compartilhada entre tabelas)  |
| View `users_without_deleted`      | Somente os registros ativos; é a origem do seu schema         |
| Trigger `soft_delete_user`        | `INSTEAD OF DELETE` na view: chama a função em vez de apagar  |
| Índice `users_deleted_at_index`   | Índice parcial, `WHERE deleted_at IS NULL`                    |

```
Repo.delete(user)
  -> DELETE FROM users_without_deleted WHERE id = ...
  -> trigger soft_delete_user (INSTEAD OF DELETE)
  -> public.soft_delete()
  -> UPDATE ... SET deleted_at = current_timestamp WHERE id = ...
```

## View vs. tabela

A view é uma consulta sobre a sua tabela que filtra os registros não excluídos.
A tabela continua funcionando normalmente: retorna todos os dados, inclusive os
excluídos, e um `DELETE` nela **apaga de verdade**.

## Instalação

```elixir
def deps do
  [
    {:skeleton_soft_delete, "~> 1.0.0"}
    # ou, direto do repositório:
    # {:skeleton_soft_delete, github: "skeleton-elixir/skeleton_soft_delete"}
  ]
end
```

## Configuração

```elixir
config :skeleton_soft_delete,
  view_suffix: "_without_deleted",
  deleted_at_field_type: :utc_datetime_usec
```

Esses são os valores padrão; só declare o que quiser mudar. O schema lê a
configuração em tempo de compilação, então use `config/config.exs` e recompile
(`mix compile --force`) após alterá-la.

## Criando o contexto

Um módulo da sua aplicação concentra os `use` (opcional, mas prático):

```elixir
# lib/app/app.ex

defmodule App do
  def schema do
    quote do
      use Ecto.Schema
      import Skeleton.SoftDelete.Schema
      import Ecto.Changeset

      @primary_key {:id, :binary_id, autogenerate: true}
      @foreign_key_type :binary_id
    end
  end

  def migration do
    quote do
      use Ecto.Migration
      import Skeleton.SoftDelete.Migration
    end
  end

  defmacro __using__(which) when is_atom(which) do
    apply(__MODULE__, which, [])
  end
end
```

### Criando a migration

```elixir
# priv/repo/migrations/00000000000000_create_users.exs

defmodule App.Repo.Migrations.CreateUsers do
  use App, :migration

  def up do
    before_setup_soft_delete(:users, :user)

    create table(:users, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :email, :string

      add_soft_delete_field()

      timestamps()
    end

    create unique_index(:users, [:email])

    after_setup_soft_delete(:users, :user)
  end

  def down do
    delete_soft_delete(:users, :user)
    drop table(:users)
  end
end
```

- `before_setup_soft_delete` cria a função `soft_delete()` e remove a view e a
  trigger, caso já existam.
- `add_soft_delete_field` cria a coluna `deleted_at`.
- `after_setup_soft_delete` cria a view, o índice e a trigger.

> Com `def change` a migration roda, mas o `mix ecto.rollback` falha, porque os
> comandos SQL não são reversíveis automaticamente. Use `up`/`down`.

### Alterando a tabela

A view não enxerga colunas novas sozinha. Envolva toda alteração de colunas com
as mesmas duas chamadas, para recriá-la:

```elixir
def up do
  before_setup_soft_delete(:users, :user)

  alter table(:users) do
    add :name, :string
  end

  after_setup_soft_delete(:users, :user)
end

def down do
  before_setup_soft_delete(:users, :user)

  alter table(:users) do
    remove :name
  end

  after_setup_soft_delete(:users, :user)
end
```

### Outros schemas do PostgreSQL (prefixo)

As funções de migration aceitam o prefixo como terceiro argumento (padrão
`"public"`); crie a tabela no mesmo prefixo. A função `soft_delete()` fica sempre
em `public`.

```elixir
before_setup_soft_delete(:users, :user, "tenant_a")

create table(:users, prefix: "tenant_a") do
  add_soft_delete_field()
end

after_setup_soft_delete(:users, :user, "tenant_a")
```

### Criando o Schema

```elixir
# lib/app/accounts/user.ex

defmodule App.Accounts.User do
  use App, :schema

  schema soft_delete("users") do
    field :email, :string

    soft_delete_field()
    timestamps()
  end

  def with_deleted do
    {"users", App.Accounts.User}
  end
end
```

A partir de agora, um `Repo.delete` de um registro lido por `User` apenas o marca
como excluído, e as consultas em `User` não o retornam mais.

Para incluir os excluídos, use `User.with_deleted()` (função que você declara no
schema, como acima):

```elixir
Repo.all(User)                  # somente ativos
Repo.all(User.with_deleted())   # todos, inclusive os excluídos
```

Para restaurar um registro:

```elixir
User.with_deleted()
|> Repo.get!(id)
|> Ecto.Changeset.change(deleted_at: nil)
|> Repo.update!()
```

## Cuidados

- **`with_deleted` apaga de verdade.** Um `Repo.delete` de um registro carregado
  por essa origem, ou um `Repo.delete_all(User.with_deleted())`, remove a linha
  definitivamente.
- **Constraints precisam de `:name`.** O Ecto deduz o nome a partir da view:
  use `unique_constraint(:email, name: :users_email_index)`.
- **Índices únicos incluem os excluídos.** Para reaproveitar um valor, crie um
  índice parcial: `unique_index(:users, [:email], where: "deleted_at IS NULL")`.
- **`ON DELETE` não dispara.** A exclusão é um `UPDATE`; trate os registros
  filhos na aplicação.
- **A tabela precisa de uma coluna `id`.**
- **Fuso horário.** `deleted_at` recebe `current_timestamp` no `TimeZone` da
  sessão do PostgreSQL; mantenha-o em UTC.

## Skill para o Claude

A pasta `skills/skeleton-soft-delete-lib` traz uma skill que ensina o Claude a
instalar, configurar e usar a biblioteca. Ela vem com a dependência instalada do
GitHub (a versão 1.0.0 do Hex não a inclui). Na raiz do seu projeto, crie um
link simbólico:

```sh
mkdir -p .claude/skills
ln -s ../../deps/skeleton_soft_delete/skills/skeleton-soft-delete-lib .claude/skills/skeleton-soft-delete-lib
```

Ou copie, se preferir versionar o conteúdo (repita após atualizar a biblioteca):

```sh
mkdir -p .claude/skills
cp -R deps/skeleton_soft_delete/skills/skeleton-soft-delete-lib .claude/skills/
```

## Desenvolvimento

Requer Elixir 1.15 ou superior (exigência das dependências travadas no
`mix.lock`) e um PostgreSQL acessível. O padrão é `localhost`, ajustável pelas
variáveis `POSTGRES_HOST`, `POSTGRES_USERNAME` e `POSTGRES_PASSWORD`.

```sh
mix deps.get
mix test   # cria e migra o banco skeleton_soft_delete_test
mix docs
```

## Licença

[MIT](LICENSE)
