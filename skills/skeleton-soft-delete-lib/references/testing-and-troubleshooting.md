[English](testing-and-troubleshooting.md) | [Português (Brasil)](testing-and-troubleshooting.pt-BR.md)

# Testing, troubleshooting and limitations

## Testing

The test database needs the migrations applied (they create the view and the
trigger). `Ecto.Adapters.SQL.Sandbox` works as usual.

```elixir
defmodule App.Accounts.UserSoftDeleteTest do
  use App.DataCase

  alias App.Accounts.User
  alias App.Repo

  test "delete only marks the record" do
    user = Repo.insert!(%User{email: "jon@example.com"})

    Repo.delete!(user)

    refute Repo.get(User, user.id)
    assert Repo.get(User.with_deleted(), user.id).deleted_at
  end

  test "the email can be reused with a partial unique index" do
    user = Repo.insert!(%User{email: "ana@example.com"})
    Repo.delete!(user)

    assert Repo.insert!(%User{email: "ana@example.com"})
  end
end
```

`current_timestamp` is the start time of the transaction. In the sandbox, each
test is one transaction: do not compare `deleted_at` of deletions from the same
test expecting different values, nor require it to be greater than a
`DateTime.utc_now()` taken inside the test.

### The library's own tests

```sh
mix deps.get
mix test   # creates and migrates skeleton_soft_delete_test
```

Variables: `POSTGRES_HOST`, `POSTGRES_USERNAME`, `POSTGRES_PASSWORD`.

## Troubleshooting

| Symptom | Cause | Solution |
|---------|-------|----------|
| `relation "users_without_deleted" does not exist` | Migration not applied, suffix changed or wrong prefix | `mix ecto.migrate`; check `view_suffix` and `prefix` |
| `relation "users_without_deleted" already exists` | `after_setup` without `before_setup` first | Wrap the migration with both calls |
| `column "deleted_at" does not exist` in the migration | `after_setup` on a table without the column | `add_soft_delete_field()` |
| `cannot drop column ... other objects depend on it` | The view uses the column | `before_setup` / `after_setup` |
| `cannot alter type of a column used by a view or rule` | Same | Same |
| `cannot drop table ... other objects depend on it` | The view depends on the table | `delete_soft_delete` first |
| `cannot drop function soft_delete()` | There are still triggers | `delete_soft_delete` on every table |
| New column "does not exist" in queries | View created before the column | Recreate the view (new migration) |
| `cannot reverse migration command: execute` | Migration with `change/0` | Use `up`/`down` |
| `Ecto.ConstraintError` despite `unique_constraint` | Name derived from the view | Pass `name:` |
| `Ecto.StaleEntryError` on update or delete | Record already deleted | Use `with_deleted` to restore |
| `delete` removed the row | Record came from `with_deleted` or from the table | Delete records obtained through the schema (view) |
| `deleted_at` off by hours | Session `TimeZone` other than UTC | Set the session to UTC |

To pin UTC on the Repo:

```elixir
config :app, App.Repo, parameters: [timezone: "UTC"]
```

Diagnostics in `psql`:

```sql
\d+ users_without_deleted   -- columns, definition and trigger of the view
\df public.soft_delete
SHOW TimeZone;
```

## Limitations

- Permanent deletion through any direct access to the table (`with_deleted`,
  SQL).
- Requires an `id` column.
- The `on_delete` of foreign keys does not fire on soft delete.
- Regular unique indexes include deleted records; use a partial index
  `where: "deleted_at IS NULL"` (a partial index cannot serve as a plain
  `conflict_target` nor as the target of a foreign key).
- Migrations need `up`/`down`.
- `deleted_at` follows the session `TimeZone`.
- The view does not pick up new columns automatically.
- There is no ready-made restore function or `with_deleted`.
- Dropping the view does not use `CASCADE`: views of yours that depend on it must
  be dropped first and recreated afterwards.
