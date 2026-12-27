defmodule Skeleton.SoftDelete.Schema do
  @moduledoc """
  Funções para schemas Ecto de tabelas com soft delete.

  O schema aponta para a **view** (`users_without_deleted`), e não para a tabela.
  Assim, consultas não enxergam registros excluídos e um `Repo.delete/1` dispara
  a trigger da view, que apenas preenche `deleted_at`. A view e a trigger são
  criadas por `Skeleton.SoftDelete.Migration`.

  `use Skeleton.SoftDelete.Schema` é um atalho para
  `import Skeleton.SoftDelete.Schema`.

  ## Exemplo

      defmodule App.Accounts.User do
        use Ecto.Schema
        use Skeleton.SoftDelete.Schema

        @primary_key {:id, :binary_id, autogenerate: true}

        schema soft_delete("users") do
          field :email, :string

          soft_delete_field()
          timestamps()
        end

        # Aponta para a tabela, incluindo os registros excluídos.
        def with_deleted do
          {"users", __MODULE__}
        end
      end

  A função `with_deleted/0` não é gerada pela biblioteca: declare-a nos schemas
  em que precisar consultar registros excluídos.

  > #### `with_deleted` apaga de verdade {: .warning}
  >
  > Registros carregados por `with_deleted/0` têm a **tabela** como origem. Um
  > `Repo.delete/1` neles, ou um `Repo.delete_all(User.with_deleted())`, é um
  > `DELETE` comum: a linha é removida definitivamente. Use essa fonte apenas
  > para leitura (ou para restaurar registros).

  ## Restaurando um registro

  A biblioteca não tem uma função de restauração. Como a origem `with_deleted`
  grava direto na tabela, basta limpar `deleted_at`:

      App.Accounts.User.with_deleted()
      |> App.Repo.get!(id)
      |> Ecto.Changeset.change(deleted_at: nil)
      |> App.Repo.update!()

  ## Nomes de constraints

  O Ecto deduz o nome das constraints a partir da origem do schema, que aqui é a
  view. Como os índices e chaves pertencem à tabela, informe o nome
  explicitamente:

      changeset
      |> Ecto.Changeset.unique_constraint(:email, name: :users_email_index)

  Sem o `:name`, o Ecto procuraria `users_without_deleted_email_index` e a
  violação levantaria `Ecto.ConstraintError`. O mesmo vale para
  `foreign_key_constraint/3`, `check_constraint/3` etc.
  """

  import Skeleton.SoftDelete.Config

  @doc """
  Declara o campo `deleted_at` dentro do bloco `schema`.

  O tipo vem de `Skeleton.SoftDelete.Config.deleted_at_field_type/0`. Quem
  preenche o campo é a trigger no banco: o struct passado a `Repo.delete/1` não é
  atualizado, então recarregue o registro para ver o valor.

      schema soft_delete("users") do
        soft_delete_field()
      end
  """
  defmacro soft_delete_field() do
    quote do
      Ecto.Schema.field(:deleted_at, deleted_at_field_type())
    end
  end

  @doc false
  defmacro __using__(_) do
    quote do
      import Skeleton.SoftDelete.Schema
    end
  end

  @doc """
  Retorna o nome da view de registros ativos de `table_name`, para usar como
  origem do schema.

  Apenas monta o nome; não acessa o banco.

      iex> Skeleton.SoftDelete.Schema.soft_delete("users")
      "users_without_deleted"

  Não confunda com a função `public.soft_delete()` do PostgreSQL, criada por
  `Skeleton.SoftDelete.Migration.create_or_replace_function/0`.
  """
  @spec soft_delete(String.t() | atom()) :: String.t()
  def soft_delete(table_name) do
    "#{table_name}#{view_suffix()}"
  end
end
