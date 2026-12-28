[English](README.md) | [Português (Brasil)](README.pt-BR.md)

# About Skeleton SoftDelete

Skeleton SoftDelete helps you handle deleted data in your application: a
`DELETE` made through your schema does not remove the row, it only fills in the
`deleted_at` column. The whole technique relies on a view, a trigger and a
function created directly in PostgreSQL.

Requires PostgreSQL and Ecto SQL 3.x.

# How it works

For a `users` table:

| PostgreSQL object                 | Role                                                          |
|-----------------------------------|---------------------------------------------------------------|
| Column `users.deleted_at`         | `NULL` = active record; filled in = deleted                   |
| Function `public.soft_delete()`   | Runs the `UPDATE` of `deleted_at` (shared across tables)      |
| View `users_without_deleted`      | Active records only; it is the source of your schema          |
| Trigger `soft_delete_user`        | `INSTEAD OF DELETE` on the view: calls the function instead of deleting |
| Index `users_deleted_at_index`    | Partial index, `WHERE deleted_at IS NULL`                     |

```
Repo.delete(user)
  -> DELETE FROM users_without_deleted WHERE id = ...
  -> trigger soft_delete_user (INSTEAD OF DELETE)
  -> public.soft_delete()
  -> UPDATE ... SET deleted_at = current_timestamp WHERE id = ...
```

## View vs. table

The view is a query over your table that filters for records that have not been
deleted. The table keeps working as usual: it returns all the data, including
deleted records, and a `DELETE` on it **really deletes**.

## Installation

```elixir
def deps do
  [
    {:skeleton_soft_delete, "~> 1.0.0"}
    # or, straight from the repository:
    # {:skeleton_soft_delete, github: "skeleton-elixir/skeleton_soft_delete"}
  ]
end
```

## Configuration

```elixir
config :skeleton_soft_delete,
  view_suffix: "_without_deleted",
  deleted_at_field_type: :utc_datetime_usec
```

These are the default values; declare only what you want to change. The schema
reads the configuration at compile time, so use `config/config.exs` and recompile
(`mix compile --force`) after changing it.

## Creating the context

A module in your application gathers the `use` calls (optional, but handy):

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

### Creating the migration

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

- `before_setup_soft_delete` creates the `soft_delete()` function and drops the
  view and the trigger, if they already exist.
- `add_soft_delete_field` creates the `deleted_at` column.
- `after_setup_soft_delete` creates the view, the index and the trigger.

> With `def change` the migration runs, but `mix ecto.rollback` fails, because
> the SQL commands cannot be reversed automatically. Use `up`/`down`.

### Altering the table

The view does not see new columns on its own. Wrap every column change with the
same two calls, so the view is recreated:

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

### Other PostgreSQL schemas (prefix)

The migration functions accept the prefix as a third argument (default
`"public"`); create the table in the same prefix. The `soft_delete()` function
always lives in `public`.

```elixir
before_setup_soft_delete(:users, :user, "tenant_a")

create table(:users, prefix: "tenant_a") do
  add_soft_delete_field()
end

after_setup_soft_delete(:users, :user, "tenant_a")
```

### Creating the schema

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

From now on, a `Repo.delete` of a record read through `User` only marks it as
deleted, and queries on `User` no longer return it.

To include deleted records, use `User.with_deleted()` (a function you declare in
the schema, as above):

```elixir
Repo.all(User)                  # active only
Repo.all(User.with_deleted())   # all, including deleted ones
```

To restore a record:

```elixir
User.with_deleted()
|> Repo.get!(id)
|> Ecto.Changeset.change(deleted_at: nil)
|> Repo.update!()
```

## Caveats

- **`with_deleted` really deletes.** A `Repo.delete` of a record loaded from that
  source, or a `Repo.delete_all(User.with_deleted())`, removes the row
  permanently.
- **Constraints need `:name`.** Ecto derives the name from the view: use
  `unique_constraint(:email, name: :users_email_index)`.
- **Unique indexes include deleted records.** To reuse a value, create a partial
  index: `unique_index(:users, [:email], where: "deleted_at IS NULL")`.
- **`ON DELETE` does not fire.** Deletion is an `UPDATE`; handle child records in
  the application.
- **The table needs an `id` column.**
- **Time zone.** `deleted_at` receives `current_timestamp` in the `TimeZone` of
  the PostgreSQL session; keep it in UTC.

## Claude skill

The `skills/skeleton-soft-delete-lib` folder holds a skill that teaches Claude to
install, configure and use the library. It comes with the dependency installed
from GitHub (version 1.0.0 on Hex does not include it). At the root of your
project, create a symbolic link:

```sh
mkdir -p .claude/skills
ln -s ../../deps/skeleton_soft_delete/skills/skeleton-soft-delete-lib .claude/skills/skeleton-soft-delete-lib
```

Or copy it, if you prefer to version the content (repeat after updating the
library):

```sh
mkdir -p .claude/skills
cp -R deps/skeleton_soft_delete/skills/skeleton-soft-delete-lib .claude/skills/
```

## Development

Requires Elixir 1.15 or later (required by the dependencies locked in `mix.lock`)
and a reachable PostgreSQL. The default is `localhost`, adjustable through the
`POSTGRES_HOST`, `POSTGRES_USERNAME` and `POSTGRES_PASSWORD` variables.

```sh
mix deps.get
mix test   # creates and migrates the skeleton_soft_delete_test database
mix docs
```

## License

[MIT](LICENSE)
