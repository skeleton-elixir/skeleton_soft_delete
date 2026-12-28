defmodule Skeleton.SoftDelete.Config do
  @moduledoc """
  Skeleton SoftDelete configuration, read from the `:skeleton_soft_delete`
  application environment.

  Both keys are optional:

  | Key                      | Default              | What it is for                                |
  |--------------------------|----------------------|-----------------------------------------------|
  | `:view_suffix`           | `"_without_deleted"` | Suffix of the active records view name        |
  | `:deleted_at_field_type` | `:utc_datetime_usec` | Ecto type of the `deleted_at` column and field |

      # config/config.exs
      config :skeleton_soft_delete,
        view_suffix: "_without_deleted",
        deleted_at_field_type: :utc_datetime_usec

  ## Be careful when changing the configuration

  `Skeleton.SoftDelete.Schema.soft_delete/1` and
  `Skeleton.SoftDelete.Schema.soft_delete_field/0` are evaluated when the schema
  is **compiled**, while `Skeleton.SoftDelete.Migration` reads the values when the
  migration is **run**. Therefore:

    * set the values in a file loaded at compile time (`config/config.exs`, not
      `config/runtime.exs`);
    * after changing them, recompile the application (`mix compile --force`);
    * views already created keep the old name until a new migration recreates
      them.
  """

  @doc """
  Suffix appended to the table name to form the view name.

  With the default configuration, the `users` table has the
  `users_without_deleted` view.

      iex> Skeleton.SoftDelete.Config.view_suffix()
      "_without_deleted"
  """
  @spec view_suffix() :: String.t()
  def view_suffix, do: config(:view_suffix, "_without_deleted")

  @doc """
  Ecto type used in the `deleted_at` column (migration) and in the field of the
  same name (schema).

      iex> Skeleton.SoftDelete.Config.deleted_at_field_type()
      :utc_datetime_usec
  """
  @spec deleted_at_field_type() :: atom()
  def deleted_at_field_type, do: config(:deleted_at_field_type, :utc_datetime_usec)

  @doc """
  Reads the key `key` from the `:skeleton_soft_delete` application environment,
  returning `default` when it has not been configured.

      iex> Skeleton.SoftDelete.Config.config(:missing_key, "default")
      "default"
  """
  @spec config(atom(), term()) :: term()
  def config(key, default \\ nil) do
    Application.get_env(:skeleton_soft_delete, key, default)
  end
end
