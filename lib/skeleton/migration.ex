defmodule Skeleton.SoftDelete.Migration do
  @moduledoc """
  Funções de migration que criam, no PostgreSQL, a estrutura do soft delete.

  Importe o módulo na migration (`import Skeleton.SoftDelete.Migration`). Para
  uma tabela `users`, com nome no singular `user`, são criados:

  | Objeto   | Nome                            | Papel                                          |
  |----------|---------------------------------|------------------------------------------------|
  | Coluna   | `deleted_at`                    | `NULL` = ativo; preenchida = excluído          |
  | Função   | `public.soft_delete()`          | Preenche `deleted_at` no lugar de apagar       |
  | View     | `users_without_deleted`         | Só as linhas com `deleted_at IS NULL`          |
  | Trigger  | `soft_delete_user`              | `INSTEAD OF DELETE` na view, chama a função    |
  | Índice   | `users_deleted_at_index`        | Parcial, `WHERE deleted_at IS NULL`            |

  O SQL gerado (com o prefixo padrão `public`) é:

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

  A função é única para o banco inteiro e compartilhada por todas as tabelas.
  Dentro da trigger, `TG_TABLE_NAME` é o nome da view: o `UPDATE` é feito nela,
  e o PostgreSQL o repassa à tabela por ser uma view simples, atualizável.

  ## Criando uma tabela

  Chame `before_setup_soft_delete/3` antes de mexer na tabela e
  `after_setup_soft_delete/3` depois:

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

  ## Alterando uma tabela

  A view guarda a lista de colunas do momento em que foi criada (o `SELECT *` é
  expandido pelo PostgreSQL). Toda alteração de colunas precisa recriá-la:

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

  As funções deste módulo usam `execute/1` com um único comando, que o Ecto não
  sabe reverter. Em migrations com `change/0` a aplicação (`up`) funciona, mas
  `mix ecto.rollback` falha com `Ecto.MigrationError`. Escreva `up/0` e `down/0`,
  como acima, se precisar de rollback.

  ## Limitações

    * A tabela precisa ter uma coluna `id` que identifique a linha: a função usa
      `WHERE id = $1`.
    * `deleted_at` recebe `current_timestamp`. Em colunas `timestamp` sem fuso
      (o que o Ecto cria para `:utc_datetime_usec`), o PostgreSQL grava o horário
      no `TimeZone` da sessão; mantenha-o em UTC para o valor ser lido
      corretamente.
    * A exclusão é um `UPDATE`: regras `ON DELETE` das chaves estrangeiras
      (`CASCADE`, `SET NULL`, `RESTRICT`) **não** são acionadas.
    * Índices únicos continuam considerando as linhas excluídas. Para permitir
      reutilizar um valor, use um índice parcial:
      `create unique_index(:users, [:email], where: "deleted_at IS NULL")`.
    * A proteção vale para `DELETE` na view. Um `DELETE` direto na tabela apaga a
      linha.
  """

  use Ecto.Migration
  import Skeleton.SoftDelete.Config

  @doc """
  Prepara o banco **antes** de criar ou alterar uma tabela com soft delete.

  Cria (ou substitui) a função `public.soft_delete()` e remove, se existirem, a
  view e a trigger da tabela, liberando as colunas para alteração.

    * `table_name` - nome da tabela, ex.: `:users`
    * `singular_name` - nome no singular, usado no nome da trigger, ex.: `:user`
    * `prefix` - schema do PostgreSQL onde está a tabela (padrão `"public"`)

  A remoção da view não usa `CASCADE`: se outros objetos dependerem dela, a
  migration falha.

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
  Adiciona a coluna `deleted_at`, dentro de `create table` ou `alter table`.

  O tipo vem de `Skeleton.SoftDelete.Config.deleted_at_field_type/0`.

      create table(:users) do
        add_soft_delete_field()
      end
  """
  def add_soft_delete_field() do
    add(:deleted_at, deleted_at_field_type())
  end

  @doc """
  Monta a estrutura do soft delete **depois** de criar ou alterar a tabela.

  Cria a view de registros ativos, o índice parcial em `deleted_at` (se ainda não
  existir) e a trigger `INSTEAD OF DELETE` na view. Recebe os mesmos argumentos
  de `before_setup_soft_delete/3`; a tabela já precisa ter a coluna `deleted_at`.

  Em um prefixo diferente de `"public"`, a tabela deve ser criada no mesmo
  prefixo:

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
  Remove a trigger e a view de uma tabela.

  A tabela, a coluna `deleted_at`, o índice e a função `public.soft_delete()`
  são mantidos. Chame antes de um `drop table`.

      delete_soft_delete(:users, :user)
  """
  @spec delete_soft_delete(atom() | String.t(), atom() | String.t(), atom() | String.t()) :: :ok
  def delete_soft_delete(table_name, singular_name, prefix \\ "public") do
    drop_trigger(prefix, table_name, singular_name)
    drop_view(prefix, table_name)
  end

  @doc """
  Remove a função `public.soft_delete()` do banco.

  Só funciona depois que todas as triggers que a usam forem removidas (veja
  `delete_soft_delete/3`); caso contrário o PostgreSQL recusa o `DROP`.
  """
  @spec delete_soft_delete_function() :: :ok
  def delete_soft_delete_function do
    execute("""
      DROP FUNCTION IF EXISTS public.soft_delete();
    """)
  end

  @doc """
  Cria ou substitui a função de trigger `public.soft_delete()`.

  A função executa `UPDATE ... SET deleted_at = current_timestamp WHERE id =
  OLD.id` na relação que disparou a trigger e retorna `OLD`, para que o `DELETE`
  conte a linha como afetada (e o Ecto não acuse registro obsoleto).

  `before_setup_soft_delete/3` já a chama.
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

  # O PostgreSQL expande o `*` na criação: colunas novas só aparecem na view
  # depois que ela é recriada.
  defp create_view(prefix, table_name) do
    execute("""
      CREATE VIEW "#{prefix}"."#{table_name}#{view_suffix()}" AS
      SELECT * FROM "#{prefix}"."#{table_name}" WHERE deleted_at IS NULL;
    """)
  end

  # Índice parcial: cobre só as linhas ativas, as mesmas que a view expõe.
  # `if_not_exists` porque o índice sobrevive à recriação da view.
  defp create_index(prefix, table_name) do
    create_if_not_exists(
      index(table_name, [:deleted_at], prefix: prefix, where: "deleted_at IS NULL")
    )
  end

  # A trigger fica na view, não na tabela: um DELETE direto na tabela continua
  # apagando a linha.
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
