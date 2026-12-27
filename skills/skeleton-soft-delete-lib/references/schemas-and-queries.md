[English](schemas-and-queries.md) | [Português (Brasil)](schemas-and-queries.pt-BR.md)

# Schemas and queries

## `Skeleton.SoftDelete.Schema` API

| Item | What it does |
|------|--------------|
| `soft_delete(table)` | Returns `"<table><view_suffix>"`; use it in `schema soft_delete("users")` |
| `soft_delete_field()` | Macro: declares `field :deleted_at` inside `schema` |
| `use Skeleton.SoftDelete.Schema` | Same as `import Skeleton.SoftDelete.Schema` |

`soft_delete/1` does not access the database and is not the SQL function
`public.soft_delete()`. `with_deleted/0` **does not exist in the library**:
declare it in each schema.

## `Skeleton.SoftDelete.Config` API

| Function | Returns |
|----------|---------|
| `view_suffix()` | `:view_suffix` or `"_without_deleted"` |
| `deleted_at_field_type()` | `:deleted_at_field_type` or `:utc_datetime_usec` |
| `config(key, default \\ nil)` | `Application.get_env(:skeleton_soft_delete, key, default)` |

## Deleting

```elixir
{:ok, deleted} = Repo.delete(user)
deleted.deleted_at      # nil: the database fills it in; reload to see it

Repo.delete_all(from u in User, where: u.email == ^email)  # also a soft delete
```

Deleting the same record again raises `Ecto.StaleEntryError`, since it is no
longer in the view.

## Querying

```elixir
Repo.all(User)                  # active
Repo.all(User.with_deleted())   # all

# deleted only
Repo.all(from u in User.with_deleted(), where: not is_nil(u.deleted_at))
```

`insert`, `update`, `insert_all` and `on_conflict` work through the view.
Calling `update` on an already deleted record raises `Ecto.StaleEntryError`, and
`update_all` does not reach deleted records.

## Associations

```elixir
schema soft_delete("posts") do
  belongs_to :author, App.Accounts.User
  soft_delete_field()
end
```

- An association to a soft delete schema reads the view: if the author was
  deleted, the preload returns `nil` and an `inner join` drops the post.
- Deleting the parent does not change the children; `on_delete` in the database
  does not fire. Handle the children in the application.
- The foreign key (`references(:users)`) points to the **table**.

To join including deleted records:

```elixir
from p in Post,
  join: u in ^User.with_deleted(),
  on: u.id == p.author_id,
  select: {p, u}
```

## Restoring

```elixir
User.with_deleted()
|> Repo.get!(id)
|> Ecto.Changeset.change(deleted_at: nil)
|> Repo.update!()
```

If a partial unique index was used and another active record already holds the
value, restoring violates the index.

## Deleting permanently

Use it only when permanent removal is intended (for example, a request to erase
personal data):

```elixir
User.with_deleted() |> Repo.get!(id) |> Repo.delete!()
```

The `on_delete` rules of foreign keys apply here. **Any** `delete` through this
source is permanent, even on active records.
