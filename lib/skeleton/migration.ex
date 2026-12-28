defmodule Skeleton.SoftDelete.Migration do
  @moduledoc """
  Migration functions that create the soft delete structure in PostgreSQL.

  Import the module in the migration (`import Skeleton.SoftDelete.Migration`). For
  a `users` table, with singular name `user`, the following are created:

  | Object   | Name                            | Role                                           |
  |----------|---------------------------------|------------------------------------------------|
  | Column   | `deleted_at`                    | `NULL` = active; filled in = deleted           |
  | Function | `public.soft_delete()`          | Fills in `deleted_at` instead of deleting      |
  | View     | `users_without_deleted`         | Only the rows with `deleted_at IS NULL`        |
  | Trigger  | `soft_delete_user`              | `INSTEAD OF DELETE` on the view, calls the function |
  | Index    | `users_deleted_at_index`        | Partial, `WHERE deleted_at IS NULL`            |

  The generated SQL (with the default `public` prefix) is:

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

  CREATE TRIGGER soft_delete_user
  INSTEAD OF DELETE ON "public"."users_without_deleted"
  FOR EACH ROW EXECUTE PROCEDURE public.soft_delete();
  ```

  There is a single function for the whole database, shared by all tables. Inside
  the trigger, `TG_TABLE_NAME` is the name of the view: the `UPDATE` is made on it,
  and PostgreSQL passes it on to the table because it is a simple, updatable view.

  ## Creating a table

  Call `before_setup_soft_delete/3` before touching the table and
  `after_setup_soft_delete/3` afterwards:

      defmodule App.Repo.Migrations.CreateUsers do
        use Ecto.Migration
        import Skeleton.SoftDelete.Migration

        def up do
          before_setup_soft_delete(:users, :user)

          create table(:users, primary_key: false) do
            add :id, :binary_id, primary_key: true
            add :email, :string

            add_soft_delete_field()
            timestamps()
          end

          after_setup_soft_delete(:users, :user)
        end

        def down do
          delete_soft_delete(:users, :user)
          drop table(:users)
        end
      end

  ## Altering a table

  The view keeps the list of columns from the moment it was created (PostgreSQL
  expands the `SELECT *`). Every column change needs to recreate it:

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

  ## Rollback

  The functions in this module use `execute/1` with a single command, which Ecto
  does not know how to reverse. In migrations with `change/0` applying (`up`)
  works, but `mix ecto.rollback` fails with `Ecto.MigrationError`. Write `up/0` and
  `down/0`, as above, if you need rollback.

  ## Limitations

    * The table must have an `id` column that identifies the row: the function uses
      `WHERE id = $1`.
    * `deleted_at` receives `current_timestamp`. In `timestamp` columns without
      time zone (what Ecto creates for `:utc_datetime_usec`), PostgreSQL stores the
      time in the session `TimeZone`; keep it in UTC so the value is read
      correctly.
    * Deletion is an `UPDATE`: the `ON DELETE` rules of foreign keys (`CASCADE`,
      `SET NULL`, `RESTRICT`) are **not** triggered.
    * Unique indexes still take deleted rows into account. To allow reusing a
      value, use a partial index:
      `create unique_index(:users, [:email], where: "deleted_at IS NULL")`.
    * The protection applies to `DELETE` on the view. A `DELETE` directly on the
      table removes the row.
  """

  use Ecto.Migration
  import Skeleton.SoftDelete.Config

  @doc """
  Prepares the database **before** creating or altering a soft delete table.

  Creates (or replaces) the `public.soft_delete()` function and drops, if they
  exist, the table's view and trigger, freeing the columns to be changed.

    * `table_name` - table name, e.g. `:users`
    * `singular_name` - singular name, used in the trigger name, e.g. `:user`
    * `prefix` - PostgreSQL schema where the table is (default `"public"`)

  Dropping the view does not use `CASCADE`: if other objects depend on it, the
  migration fails.

      before_setup_soft_delete(:users, :user)
      before_setup_soft_delete(:users, :user, "tenant_a")
  """
  @spec before_setup_soft_delete(atom() | String.t(), atom() | String.t(), atom() | String.t()) ::
          :ok
  def before_setup_soft_delete(table_name, singular_name, prefix \\ "public") do
    create_or_replace_function()
    drop_view(prefix, table_name)
    drop_trigger(prefix, table_name, singular_name)
  end

  @doc """
  Adds the `deleted_at` column, inside `create table` or `alter table`.

  The type comes from `Skeleton.SoftDelete.Config.deleted_at_field_type/0`.

      create table(:users) do
        add_soft_delete_field()
      end
  """
  def add_soft_delete_field() do
    add(:deleted_at, deleted_at_field_type())
  end

  @doc """
  Builds the soft delete structure **after** creating or altering the table.

  Creates the active records view, the partial index on `deleted_at` (if it does
  not exist yet) and the `INSTEAD OF DELETE` trigger on the view. Takes the same
  arguments as `before_setup_soft_delete/3`; the table must already have the
  `deleted_at` column.

  With a prefix other than `"public"`, the table must be created in the same
  prefix:

      before_setup_soft_delete(:users, :user, "tenant_a")

      create table(:users, prefix: "tenant_a") do
        add_soft_delete_field()
      end

      after_setup_soft_delete(:users, :user, "tenant_a")
  """
  @spec after_setup_soft_delete(atom() | String.t(), atom() | String.t(), atom() | String.t()) ::
          :ok
  def after_setup_soft_delete(table_name, singular_name, prefix \\ "public") do
    create_view(prefix, table_name)
    create_index(prefix, table_name)
    create_trigger(prefix, table_name, singular_name)
  end

  @doc """
  Drops the trigger and the view of a table.

  The table, the `deleted_at` column, the index and the `public.soft_delete()`
  function are kept. Call it before a `drop table`.

      delete_soft_delete(:users, :user)
  """
  @spec delete_soft_delete(atom() | String.t(), atom() | String.t(), atom() | String.t()) :: :ok
  def delete_soft_delete(table_name, singular_name, prefix \\ "public") do
    drop_trigger(prefix, table_name, singular_name)
    drop_view(prefix, table_name)
  end

  @doc """
  Drops the `public.soft_delete()` function from the database.

  It only works after all the triggers that use it have been removed (see
  `delete_soft_delete/3`); otherwise PostgreSQL refuses the `DROP`.
  """
  @spec delete_soft_delete_function() :: :ok
  def delete_soft_delete_function do
    execute("""
      DROP FUNCTION IF EXISTS public.soft_delete();
    """)
  end

  @doc """
  Creates or replaces the `public.soft_delete()` trigger function.

  The function runs `UPDATE ... SET deleted_at = current_timestamp WHERE id =
  OLD.id` on the relation that fired the trigger and returns `OLD`, so that the
  `DELETE` counts the row as affected (and Ecto does not report a stale record).

  `before_setup_soft_delete/3` already calls it.
  """
  @spec create_or_replace_function() :: :ok
  def create_or_replace_function do
    execute("""
      CREATE OR REPLACE FUNCTION public.soft_delete() RETURNS trigger AS $$
        DECLARE
          command text := ' SET deleted_at = current_timestamp WHERE id = $1';
        BEGIN
          EXECUTE 'UPDATE "' || TG_TABLE_SCHEMA || '"."' || TG_TABLE_NAME || '"' || command USING OLD.id;
          RETURN OLD;
        END;
      $$ LANGUAGE plpgsql;
    """)
  end

  defp drop_view(prefix, table_name) do
    execute("""
      DROP VIEW IF EXISTS "#{prefix}"."#{table_name}#{view_suffix()}";
    """)
  end

  # PostgreSQL expands the `*` at creation time: new columns only show up in the
  # view after it is recreated.
  defp create_view(prefix, table_name) do
    execute("""
      CREATE VIEW "#{prefix}"."#{table_name}#{view_suffix()}" AS
      SELECT * FROM "#{prefix}"."#{table_name}" WHERE deleted_at IS NULL;
    """)
  end

  # Partial index: covers only the active rows, the same ones the view exposes.
  # `if_not_exists` because the index survives the view being recreated.
  defp create_index(prefix, table_name) do
    create_if_not_exists(
      index(table_name, [:deleted_at], prefix: prefix, where: "deleted_at IS NULL")
    )
  end

  # The trigger lives on the view, not on the table: a DELETE directly on the
  # table still removes the row.
  defp create_trigger(prefix, table_name, singular_name) do
    execute("""
      CREATE TRIGGER soft_delete_#{singular_name}
      INSTEAD OF DELETE ON "#{prefix}"."#{table_name}#{view_suffix()}"
      FOR EACH ROW EXECUTE PROCEDURE public.soft_delete();
    """)
  end

  defp drop_trigger(prefix, table_name, singular_name) do
    execute("""
      DROP TRIGGER IF EXISTS soft_delete_#{singular_name}
      ON "#{prefix}"."#{table_name}#{view_suffix()}"
    """)
  end
end
