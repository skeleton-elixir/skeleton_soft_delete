[English](testing-and-troubleshooting.md) | [Português (Brasil)](testing-and-troubleshooting.pt-BR.md)

# Testes, problemas e limitações

## Testar

O banco de teste precisa ter as migrations aplicadas (a view e a trigger são
criadas por elas). O `Ecto.Adapters.SQL.Sandbox` funciona normalmente.

```elixir
defmodule App.Accounts.UserSoftDeleteTest do
  use App.DataCase

  alias App.Accounts.User
  alias App.Repo

  test "delete apenas marca o registro" do
    user = Repo.insert!(%User{email: "jon@example.com"})

    Repo.delete!(user)

    refute Repo.get(User, user.id)
    assert Repo.get(User.with_deleted(), user.id).deleted_at
  end

  test "o e-mail pode ser reutilizado com índice único parcial" do
    user = Repo.insert!(%User{email: "ana@example.com"})
    Repo.delete!(user)

    assert Repo.insert!(%User{email: "ana@example.com"})
  end
end
```

`current_timestamp` é o horário de início da transação. No sandbox, cada teste é
uma transação: não compare `deleted_at` de exclusões do mesmo teste esperando
valores diferentes, nem exija que seja maior que um `DateTime.utc_now()` obtido
dentro do teste.

### Testes da própria biblioteca

```sh
mix deps.get
mix test   # cria e migra skeleton_soft_delete_test
```

Variáveis: `POSTGRES_HOST`, `POSTGRES_USERNAME`, `POSTGRES_PASSWORD`.

## Problemas

| Sintoma | Causa | Solução |
|---------|-------|---------|
| `relation "users_without_deleted" does not exist` | Migration não aplicada, sufixo alterado ou prefixo errado | `mix ecto.migrate`; confira `view_suffix` e `prefix` |
| `relation "users_without_deleted" already exists` | `after_setup` sem `before_setup` antes | Envolva a migration com as duas chamadas |
| `column "deleted_at" does not exist` na migration | `after_setup` em tabela sem a coluna | `add_soft_delete_field()` |
| `cannot drop column ... other objects depend on it` | A view usa a coluna | `before_setup` / `after_setup` |
| `cannot alter type of a column used by a view or rule` | Idem | Idem |
| `cannot drop table ... other objects depend on it` | A view depende da tabela | `delete_soft_delete` antes |
| `cannot drop function soft_delete()` | Ainda há triggers | `delete_soft_delete` em todas as tabelas |
| Coluna nova "não existe" nas consultas | View criada antes da coluna | Recrie a view (nova migration) |
| `cannot reverse migration command: execute` | Migration com `change/0` | Use `up`/`down` |
| `Ecto.ConstraintError` apesar do `unique_constraint` | Nome deduzido da view | Informe `name:` |
| `Ecto.StaleEntryError` ao atualizar ou excluir | Registro já excluído | Use `with_deleted` para restaurar |
| `delete` removeu a linha | Registro veio de `with_deleted` ou da tabela | Exclua registros obtidos pelo schema (view) |
| `deleted_at` com horas de diferença | `TimeZone` da sessão diferente de UTC | Configure a sessão em UTC |

Para fixar UTC no Repo:

```elixir
config :app, App.Repo, parameters: [timezone: "UTC"]
```

Diagnóstico no `psql`:

```sql
\d+ users_without_deleted   -- colunas, definição e trigger da view
\df public.soft_delete
SHOW TimeZone;
```

## Limitações

- Exclusão definitiva por qualquer acesso direto à tabela (`with_deleted`, SQL).
- Exige coluna `id`.
- `on_delete` das chaves estrangeiras não dispara no soft delete.
- Índices únicos comuns incluem os excluídos; use índice parcial
  `where: "deleted_at IS NULL"` (um índice parcial não serve de `conflict_target`
  simples nem de alvo de chave estrangeira).
- Migrations precisam de `up`/`down`.
- `deleted_at` segue o `TimeZone` da sessão.
- A view não acompanha colunas novas automaticamente.
- Não há função de restauração nem `with_deleted` prontos.
- A remoção da view não usa `CASCADE`: views suas que dependam dela precisam ser
  removidas antes e recriadas depois.
