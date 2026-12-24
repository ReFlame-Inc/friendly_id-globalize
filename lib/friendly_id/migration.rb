# frozen_string_literal: true

class AddLocaleToFriendlyIdSlugs < (
  ActiveRecord::VERSION::MAJOR >= 5 ?
    ActiveRecord::Migration["#{ActiveRecord::VERSION::MAJOR}.#{ActiveRecord::VERSION::MINOR}"] :
    ActiveRecord::Migration
)
  def up
    add_column :friendly_id_slugs, :locale, :string, limit: 16

    remove_index :friendly_id_slugs, [:slug, :sluggable_type]
    add_index :friendly_id_slugs, [:slug, :sluggable_type, :locale],
      length: { slug: 140, sluggable_type: 50, locale: 16 }
    remove_index :friendly_id_slugs, [:slug, :sluggable_type, :scope]
    add_index :friendly_id_slugs, [:slug, :sluggable_type, :scope, :locale],
      length: { slug: 70, sluggable_type: 50, scope: 70, locale: 16 },
      unique: true,
      name: :index_friendly_id_slugs_uniqueness
    add_index :friendly_id_slugs, :locale
  end

  def down
    remove_index :friendly_id_slugs, :locale
    remove_index :friendly_id_slugs, name: :index_friendly_id_slugs_uniqueness
    add_index :friendly_id_slugs, [:slug, :sluggable_type, :scope],
      length: { slug: 70, sluggable_type: 50, scope: 70 },
      unique: true
    remove_index :friendly_id_slugs, [:slug, :sluggable_type, :locale]
    add_index :friendly_id_slugs, [:slug, :sluggable_type],
      length: { slug: 140, sluggable_type: 50 }

    remove_column :friendly_id_slugs, :locale
  end
end
