[English](schemas-and-queries.md) | [Português (Brasil)](schemas-and-queries.pt-BR.md)

# Schemas e consultas

## API de `Skeleton.SoftDelete.Schema`

| Item | O que faz |
|------|-----------|
| `soft_delete(tabela)` | Devolve `"<tabela><view_suffix>"`; use em `schema soft_delete("users")` |
| `soft_delete_field()` | Macro: declara `field :deleted_at` dentro de `schema` |
| `use Skeleton.SoftDelete.Schema` | Equivale a `import Skeleton.SoftDelete.Schema` |

`soft_delete/1` não acessa o banco e não é a função SQL `public.soft_delete()`.
`with_deleted/0` **não existe na biblioteca**: declare em cada schema.

## API de `Skeleton.SoftDelete.Config`

| Função | Retorno |
|--------|---------|
| `view_suffix()` | `:view_suffix` ou `"_without_deleted"` |
| `deleted_at_field_type()` | `:deleted_at_field_type` ou `:utc_datetime_usec` |
| `config(chave, padrão \\ nil)` | `Application.get_env(:skeleton_soft_delete, chave, padrão)` |

## Excluir

```elixir
{:ok, deleted} = Repo.delete(user)
deleted.deleted_at      # nil: quem preenche é o banco; recarregue para ver

Repo.delete_all(from u in User, where: u.email == ^email)  # também é soft delete
```

Excluir de novo o mesmo registro levanta `Ecto.StaleEntryError`, pois ele já não
está na view.

## Consultar

```elixir
Repo.all(User)                  # ativos
Repo.all(User.with_deleted())   # todos

# somente excluídos
Repo.all(from u in User.with_deleted(), where: not is_nil(u.deleted_at))
```

`insert`, `update`, `insert_all` e `on_conflict` funcionam pela view. `update` de
um registro já excluído levanta `Ecto.StaleEntryError`, e `update_all` não
alcança os excluídos.

## Associações

```elixir
schema soft_delete("posts") do
  belongs_to :author, App.Accounts.User
  soft_delete_field()
end
```

- A associação para um schema com soft delete lê a view: se o autor foi excluído,
  o preload devolve `nil` e um `inner join` descarta o post.
- A exclusão do pai não altera os filhos; `on_delete` no banco não dispara. Trate
  os filhos na aplicação.
- A chave estrangeira (`references(:users)`) aponta para a **tabela**.

Para juntar incluindo os excluídos:

```elixir
from p in Post,
  join: u in ^User.with_deleted(),
  on: u.id == p.author_id,
  select: {p, u}
```

## Restaurar

```elixir
User.with_deleted()
|> Repo.get!(id)
|> Ecto.Changeset.change(deleted_at: nil)
|> Repo.update!()
```

Se um índice único parcial foi usado e outro registro ativo já ocupa o valor, a
restauração viola o índice.

## Apagar de vez

Use só quando a remoção definitiva for intencional (por exemplo, pedido de
eliminação de dados pessoais):

```elixir
User.with_deleted() |> Repo.get!(id) |> Repo.delete!()
```

Aqui valem as regras `on_delete` das chaves estrangeiras. **Qualquer** `delete`
por essa origem é definitivo, mesmo em registros ativos.
