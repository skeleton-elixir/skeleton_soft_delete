---
name: skeleton-soft-delete-lib
description: Guia da biblioteca Elixir skeleton_soft_delete (soft delete com view, trigger e função no PostgreSQL) para instalar, configurar, usar, testar e depurar. Use ao adicionar ou manter exclusão lógica em um projeto Elixir/Ecto que usa esta biblioteca; ao ver `Skeleton.SoftDelete`, `soft_delete("tabela")`, `soft_delete_field`, `before_setup_soft_delete`, `after_setup_soft_delete`, `add_soft_delete_field`, `deleted_at` ou views `*_without_deleted`; ao escrever migration que cria ou altera tabela com soft delete; ao consultar, restaurar ou apagar de vez registros excluídos; ou diante de erros como "cannot drop column ... other objects depend on it", "relation ..._without_deleted does not exist", Ecto.ConstraintError, Ecto.StaleEntryError ou rollback que falha.
---

[English](SKILL.md) | [Português (Brasil)](SKILL.pt-BR.md)

# skeleton_soft_delete

Soft delete feito no banco: o schema Ecto aponta para uma **view** que só mostra
registros ativos; um `DELETE` nessa view dispara uma trigger `INSTEAD OF DELETE`
que preenche `deleted_at` em vez de apagar. Requer PostgreSQL e Ecto SQL 3.x.

## Regras que evitam perda de dados e erros

Leia antes de escrever código.

1. **Nunca chame `delete` em algo lido por `with_deleted`.** A origem é a tabela:
   `Repo.delete/1` e `Repo.delete_all/1` apagam a linha definitivamente.
2. **Toda alteração de colunas** fica entre `before_setup_soft_delete` e
   `after_setup_soft_delete`.
3. **Use `up`/`down`**, não `change/0`: o rollback de `change/0` falha.
4. **Dê `:name` às constraints** no changeset
   (`unique_constraint(:email, name: :users_email_index)`).
5. **A exclusão é um `UPDATE`:** `on_delete` das chaves estrangeiras não dispara.
6. **A tabela precisa de uma coluna `id`.**
7. **Sessão do PostgreSQL em UTC**, senão `deleted_at` é gravado em horário local.

## Instalação

```elixir
# mix.exs
def deps do
  [
    {:skeleton_soft_delete, "~> 1.0.0"},
    # ou do repositório (necessário para ter esta skill em deps/):
    # {:skeleton_soft_delete, github: "skeleton-elixir/skeleton_soft_delete"},
    {:ecto_sql, "~> 3.0"},
    {:postgrex, ">= 0.0.0"}
  ]
end
```

```sh
mix deps.get
```

Não há passo de instalação no banco: a primeira chamada de
`before_setup_soft_delete` cria a função `public.soft_delete()`.

## Configuração (opcional)

```elixir
# config/config.exs
config :skeleton_soft_delete,
  view_suffix: "_without_deleted",          # padrão
  deleted_at_field_type: :utc_datetime_usec # padrão
```

O schema lê esses valores na **compilação** e a migration na **execução**. Use
`config/config.exs` (não `runtime.exs`), rode `mix compile --force` após mudar e
lembre que views já criadas mantêm o nome antigo.

## Início rápido

Macro da aplicação (opcional; os exemplos desta skill a usam):

```elixir
defmodule App do
  def schema do
    quote do
      use Ecto.Schema
      import Ecto.Changeset
      import Skeleton.SoftDelete.Schema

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

  defmacro __using__(which) when is_atom(which), do: apply(__MODULE__, which, [])
end
```

Migration:

```elixir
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

    create unique_index(:users, [:email], where: "deleted_at IS NULL")

    after_setup_soft_delete(:users, :user)
  end

  def down do
    delete_soft_delete(:users, :user)
    drop table(:users)
  end
end
```

Schema:

```elixir
defmodule App.Accounts.User do
  use App, :schema

  schema soft_delete("users") do
    field :email, :string

    soft_delete_field()
    timestamps()
  end

  def changeset(user, attrs) do
    user
    |> cast(attrs, [:email])
    |> unique_constraint(:email, name: :users_email_index)
  end

  # Inclui os excluídos. Somente leitura e restauração.
  def with_deleted, do: {"users", __MODULE__}
end
```

Uso:

```elixir
{:ok, _} = Repo.delete(user)            # marca deleted_at
Repo.get(User, user.id)                 # nil
Repo.get(User.with_deleted(), user.id)  # %User{deleted_at: ~U[...]}
```

## Referências

Abra conforme a tarefa:

- [references/migrations.pt-BR.md](references/migrations.pt-BR.md): criar, alterar, adicionar
  a uma tabela existente, remover, prefixos, SQL gerado e todas as funções de
  migration.
- [references/schemas-and-queries.pt-BR.md](references/schemas-and-queries.pt-BR.md):
  macros de schema, `Config`, consultas, associações, restauração e exclusão
  definitiva.
- [references/testing-and-troubleshooting.pt-BR.md](references/testing-and-troubleshooting.pt-BR.md): testes,
  solução de problemas e limitações.
