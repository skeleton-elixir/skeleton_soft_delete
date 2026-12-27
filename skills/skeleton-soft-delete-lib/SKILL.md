---
name: skeleton-soft-delete-lib
description: Guide to the Elixir library skeleton_soft_delete (soft delete with a view, trigger and function in PostgreSQL) covering installation, configuration, usage, testing and debugging. Use when adding or maintaining soft deletion in an Elixir/Ecto project that uses this library; when you see `Skeleton.SoftDelete`, `soft_delete("table")`, `soft_delete_field`, `before_setup_soft_delete`, `after_setup_soft_delete`, `add_soft_delete_field`, `deleted_at` or `*_without_deleted` views; when writing a migration that creates or alters a soft delete table; when querying, restoring or permanently deleting soft-deleted records; or when facing errors such as "cannot drop column ... other objects depend on it", "relation ..._without_deleted does not exist", Ecto.ConstraintError, Ecto.StaleEntryError or a failing rollback.
---

[English](SKILL.md) | [Português (Brasil)](SKILL.pt-BR.md)

# skeleton_soft_delete

Soft delete done in the database: the Ecto schema points to a **view** that only
shows active records; a `DELETE` on that view fires an `INSTEAD OF DELETE`
trigger that fills in `deleted_at` instead of deleting. Requires PostgreSQL and
Ecto SQL 3.x.

## Rules that prevent data loss and errors

Read before writing code.

1. **Never call `delete` on something read through `with_deleted`.** The source
   is the table: `Repo.delete/1` and `Repo.delete_all/1` remove the row
   permanently.
2. **Every column change** goes between `before_setup_soft_delete` and
   `after_setup_soft_delete`.
3. **Use `up`/`down`**, not `change/0`: rolling back `change/0` fails.
4. **Give constraints a `:name`** in the changeset
   (`unique_constraint(:email, name: :users_email_index)`).
5. **Deletion is an `UPDATE`:** the `on_delete` of foreign keys does not fire.
6. **The table needs an `id` column.**
7. **PostgreSQL session in UTC**, otherwise `deleted_at` is stored in local time.

## Installation

```elixir
# mix.exs
def deps do
  [
    {:skeleton_soft_delete, "~> 1.0.0"},
    # or from the repository (needed to have this skill in deps/):
    # {:skeleton_soft_delete, github: "skeleton-elixir/skeleton_soft_delete"},
    {:ecto_sql, "~> 3.0"},
    {:postgrex, ">= 0.0.0"}
  ]
end
```

```sh
mix deps.get
```

There is no database installation step: the first call to
`before_setup_soft_delete` creates the `public.soft_delete()` function.

## Configuration (optional)

```elixir
# config/config.exs
config :skeleton_soft_delete,
  view_suffix: "_without_deleted",          # default
  deleted_at_field_type: :utc_datetime_usec # default
```

The schema reads these values at **compile time** and the migration at **run
time**. Use `config/config.exs` (not `runtime.exs`), run `mix compile --force`
after changing them and remember that existing views keep the old name.

## Quick start

Application macro (optional; the examples in this skill use it):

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

  # Includes deleted records. Reading and restoring only.
  def with_deleted, do: {"users", __MODULE__}
end
```

Usage:

```elixir
{:ok, _} = Repo.delete(user)            # sets deleted_at
Repo.get(User, user.id)                 # nil
Repo.get(User.with_deleted(), user.id)  # %User{deleted_at: ~U[...]}
```

## References

Open according to the task:

- [references/migrations.md](references/migrations.md): creating, altering,
  adding to an existing table, removing, prefixes, generated SQL and all the
  migration functions.
- [references/schemas-and-queries.md](references/schemas-and-queries.md): schema
  macros, `Config`, queries, associations, restoring and permanent deletion.
- [references/testing-and-troubleshooting.md](references/testing-and-troubleshooting.md):
  testing, troubleshooting and limitations.
