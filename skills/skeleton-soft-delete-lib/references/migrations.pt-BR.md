[English](migrations.md) | [Português (Brasil)](migrations.pt-BR.md)

# Migrations

Todas as funções abaixo vêm de `Skeleton.SoftDelete.Migration`
(`import Skeleton.SoftDelete.Migration`).

## Funções

| Função | O que faz |
|--------|-----------|
| `before_setup_soft_delete(tabela, singular, prefixo \\ "public")` | Cria ou substitui `public.soft_delete()`; remove a view e a trigger, se existirem |
| `add_soft_delete_field()` | Coluna `deleted_at`, dentro de `create table` ou `alter table` |
| `after_setup_soft_delete(tabela, singular, prefixo \\ "public")` | Cria a view, o índice parcial (se não existir) e a trigger |
| `delete_soft_delete(tabela, singular, prefixo \\ "public")` | Remove trigger e view; mantém tabela, coluna, índice e função |
| `create_or_replace_function()` | Só a função `public.soft_delete()` (o `before_setup` já a chama) |
| `delete_soft_delete_function()` | `DROP FUNCTION`; falha enquanto houver trigger usando-a |

`singular` só entra no nome da trigger (`soft_delete_<singular>`). Use o mesmo
valor em todas as chamadas da mesma tabela.

## O que é criado

Para `before_setup_soft_delete(:users, :user)` +
`after_setup_soft_delete(:users, :user)`:

```sql
CREATE OR REPLACE FUNCTION public.soft_delete() RETURNS trigger AS $$
  DECLARE
    command text := ' SET deleted_at = current_timestamp WHERE id = $1';
  BEGIN
    EXECUTE 'UPDATE "' || TG_TABLE_SCHEMA || '"."' || TG_TABLE_NAME || '"' || command USING OLD.id;
    RETURN OLD;
  END;
$$ LANGUAGE plpgsql;

CREATE VIEW "public"."users_without_deleted" AS
SELECT * FROM "public"."users" WHERE deleted_at IS NULL;

CREATE INDEX IF NOT EXISTS users_deleted_at_index
ON public.users (deleted_at) WHERE deleted_at IS NULL;

CREATE TRIGGER soft_delete_user
INSTEAD OF DELETE ON "public"."users_without_deleted"
FOR EACH ROW EXECUTE PROCEDURE public.soft_delete();
```

(O índice é gerado pelo Ecto; o SQL acima é o equivalente.)

`TG_TABLE_NAME` é o nome da view: o `UPDATE` passa por ela, e o PostgreSQL o
repassa à tabela por ser uma view atualizável.

## Criar uma tabela

Veja o "Início rápido" em [SKILL.pt-BR.md](../SKILL.pt-BR.md). Ordem: `before_setup`,
`create table` com `add_soft_delete_field()`, índices, `after_setup`.

## Alterar colunas

O PostgreSQL expande o `SELECT *` ao criar a view. Sem recriá-la, colunas novas
não aparecem, e alterar ou remover colunas usadas por ela falha.

```elixir
defmodule App.Repo.Migrations.AddNameToUsers do
  use App, :migration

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
end
```

## Adicionar soft delete a uma tabela existente

A tabela precisa ter a coluna `id`.

```elixir
defmodule App.Repo.Migrations.AddSoftDeleteToTags do
  use App, :migration

  def up do
    before_setup_soft_delete(:tags, :tag)

    alter table(:tags) do
      add_soft_delete_field()
    end

    after_setup_soft_delete(:tags, :tag)
  end

  def down do
    delete_soft_delete(:tags, :tag)

    alter table(:tags) do
      remove :deleted_at
    end
  end
end
```

Depois, troque o schema para `soft_delete("tags")` e acrescente
`soft_delete_field()`.

> **Cuidado no `down`:** remover `deleted_at` faz os registros excluídos voltarem
> a parecer ativos. Decida antes o que fazer com eles.

## Remover uma tabela

A view depende da tabela, então remova-a primeiro:

```elixir
def up do
  delete_soft_delete(:users, :user)
  drop table(:users)
end
```

O `down` precisa recriar a tabela e chamar `after_setup_soft_delete`.

## Prefixo (schema do PostgreSQL)

O terceiro argumento é o prefixo; crie a tabela no mesmo. O schema do PostgreSQL
já deve existir. A função `soft_delete()` fica sempre em `public`.

```elixir
defmodule App.Repo.Migrations.CreateTenantItems do
  use App, :migration

  def up do
    before_setup_soft_delete(:items, :item, "tenant_a")

    create table(:items, primary_key: false, prefix: "tenant_a") do
      add :id, :binary_id, primary_key: true
      add_soft_delete_field()
    end

    after_setup_soft_delete(:items, :item, "tenant_a")
  end

  def down do
    delete_soft_delete(:items, :item, "tenant_a")
    drop table(:items, prefix: "tenant_a")
  end
end
```

Nas consultas: `Repo.all(Item, prefix: "tenant_a")`.

## Desinstalar

1. `delete_soft_delete/3` para cada tabela.
2. `delete_soft_delete_function()`.
3. Ajuste os schemas e decida o destino das linhas com `deleted_at` preenchido.

## Rollback

`execute/1` com um só comando não é reversível. Com `def change`, o `up` funciona
e `mix ecto.rollback` levanta `Ecto.MigrationError`. Escreva sempre `up`/`down`.
