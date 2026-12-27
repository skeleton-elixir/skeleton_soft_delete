defmodule Skeleton.SoftDelete.Config do
  @moduledoc """
  Configuração do Skeleton SoftDelete, lida do ambiente da aplicação
  `:skeleton_soft_delete`.

  As duas chaves são opcionais:

  | Chave                    | Padrão               | Para que serve                                |
  |--------------------------|----------------------|-----------------------------------------------|
  | `:view_suffix`           | `"_without_deleted"` | Sufixo do nome da view de registros ativos    |
  | `:deleted_at_field_type` | `:utc_datetime_usec` | Tipo Ecto da coluna e do campo `deleted_at`   |

      # config/config.exs
      config :skeleton_soft_delete,
        view_suffix: "_without_deleted",
        deleted_at_field_type: :utc_datetime_usec

  ## Atenção ao alterar a configuração

  `Skeleton.SoftDelete.Schema.soft_delete/1` e
  `Skeleton.SoftDelete.Schema.soft_delete_field/0` são avaliados quando o schema
  é **compilado**, enquanto `Skeleton.SoftDelete.Migration` lê os valores quando
  a migration é **executada**. Por isso:

    * defina os valores em um arquivo carregado na compilação
      (`config/config.exs`, e não `config/runtime.exs`);
    * após mudá-los, recompile a aplicação (`mix compile --force`);
    * views já criadas mantêm o nome antigo até serem recriadas por uma nova
      migration.
  """

  @doc """
  Sufixo acrescentado ao nome da tabela para formar o nome da view.

  Com a configuração padrão, a tabela `users` tem a view
  `users_without_deleted`.

      iex> Skeleton.SoftDelete.Config.view_suffix()
      "_without_deleted"
  """
  @spec view_suffix() :: String.t()
  def view_suffix, do: config(:view_suffix, "_without_deleted")

  @doc """
  Tipo Ecto usado na coluna `deleted_at` (migration) e no campo de mesmo nome
  (schema).

      iex> Skeleton.SoftDelete.Config.deleted_at_field_type()
      :utc_datetime_usec
  """
  @spec deleted_at_field_type() :: atom()
  def deleted_at_field_type, do: config(:deleted_at_field_type, :utc_datetime_usec)

  @doc """
  Lê a chave `key` do ambiente da aplicação `:skeleton_soft_delete`, devolvendo
  `default` quando ela não foi configurada.

      iex> Skeleton.SoftDelete.Config.config(:chave_inexistente, "padrão")
      "padrão"
  """
  @spec config(atom(), term()) :: term()
  def config(key, default \\ nil) do
    Application.get_env(:skeleton_soft_delete, key, default)
  end
end
