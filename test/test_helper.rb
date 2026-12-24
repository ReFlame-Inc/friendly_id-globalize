# frozen_string_literal: true

require "bundler/setup"
require "active_support/all"
require "active_record"
require "friendly_id"
require "friendly_id/globalize"
require "globalize"
require "minitest/autorun"

ActiveRecord::Base.establish_connection(adapter: "sqlite3", database: ":memory:")
ActiveRecord::Migration.verbose = false
I18n.enforce_available_locales = false

ActiveRecord::Schema.define do
  create_table :friendly_id_slugs, force: true do |t|
    t.string   :slug,           null: false
    t.integer  :sluggable_id,   null: false
    t.string   :sluggable_type, limit: 50
    t.string   :scope
    t.string   :locale,         limit: 16
    t.datetime :created_at
  end

  add_index :friendly_id_slugs, [:sluggable_type, :sluggable_id]
  add_index :friendly_id_slugs, [:slug, :sluggable_type, :locale],
    length: { slug: 140, sluggable_type: 50, locale: 16 }
  add_index :friendly_id_slugs, [:slug, :sluggable_type, :scope, :locale],
    length: { slug: 70, sluggable_type: 50, scope: 70, locale: 16 },
    unique: true,
    name: :index_friendly_id_slugs_uniqueness
  add_index :friendly_id_slugs, :locale

  create_table :articles, force: true do |t|
    t.string  :name
    t.integer :position
  end

  create_table :article_translations, force: true do |t|
    t.integer  :article_id, null: false
    t.string   :locale,     null: false
    t.string   :title
    t.string   :my_slug
    t.timestamps null: false
  end

  create_table :plain_history_items, force: true do |t|
    t.string :name
    t.string :slug
  end

  create_table :products, force: true do |t|
    t.integer :position
  end

  create_table :product_translations, force: true do |t|
    t.integer  :product_id, null: false
    t.string   :locale,     null: false
    t.string   :name
    t.string   :description
    t.string   :slug
    t.timestamps null: false
  end

  create_table :combo_records, force: true do |t|
    t.integer :tenant_id
  end

  create_table :combo_record_translations, force: true do |t|
    t.integer  :combo_record_id, null: false
    t.string   :locale,          null: false
    t.string   :title
    t.string   :slug
    t.string   :permalink
    t.timestamps null: false
  end
end

class Article < ActiveRecord::Base
  translates :my_slug, :title, fallbacks_for_empty_translations: true
  accepts_nested_attributes_for :translations

  extend FriendlyId
  friendly_id :title, use: :globalize, slug_column: :my_slug
end

class PlainHistoryItem < ActiveRecord::Base
  extend FriendlyId
  friendly_id :name, use: :history
end

class Product < ActiveRecord::Base
  translates :name, :description, :slug, fallbacks_for_empty_translations: true
  accepts_nested_attributes_for :translations

  extend FriendlyId
  friendly_id :name, use: [:history, :globalize]
end

class ReverseOrderRecord < ActiveRecord::Base
  self.table_name = "combo_records"
  translates :title, :slug,
    table_name: "combo_record_translations",
    foreign_key: :combo_record_id,
    fallbacks_for_empty_translations: true

  extend FriendlyId
  friendly_id :title, use: [:globalize, :history]
end

class CustomPermalinkHistoryRecord < ActiveRecord::Base
  self.table_name = "combo_records"
  translates :title, :permalink,
    table_name: "combo_record_translations",
    foreign_key: :combo_record_id,
    fallbacks_for_empty_translations: true

  extend FriendlyId
  friendly_id :title, use: [:history, :globalize], slug_column: :permalink
end

class FindersHistoryRecord < ActiveRecord::Base
  self.table_name = "combo_records"
  translates :title, :slug,
    table_name: "combo_record_translations",
    foreign_key: :combo_record_id,
    fallbacks_for_empty_translations: true

  extend FriendlyId
  friendly_id :title, use: [:finders, :globalize, :history]
end

class ScopedHistoryRecord < ActiveRecord::Base
  self.table_name = "combo_records"
  translates :title, :slug,
    table_name: "combo_record_translations",
    foreign_key: :combo_record_id,
    fallbacks_for_empty_translations: true

  extend FriendlyId
  friendly_id :title, use: [:scoped, :history, :globalize], scope: :tenant_id
end

module FriendlyIdGlobalizeTestHelpers
  def setup
    super
    @previous_locale = I18n.locale
    @previous_default_locale = I18n.default_locale
    @previous_globalize_locale = Globalize.storage[:globalize_locale]
    @previous_fallbacks = Globalize.storage[:globalize_fallbacks]&.dup

    I18n.default_locale = :en
    I18n.locale = :en
    Globalize.locale = nil
    Globalize.fallbacks = {
      en: [:en, :es, :fr, :de],
      es: [:es, :en, :fr, :de],
      fr: [:fr, :en, :es, :de],
      de: [:de, :en, :es, :fr]
    }
  end

  def teardown
    Globalize.storage[:globalize_fallbacks] = @previous_fallbacks
    Globalize.storage[:globalize_locale] = @previous_globalize_locale
    I18n.default_locale = @previous_default_locale
    I18n.locale = @previous_locale
    super
  end

  def transaction
    ActiveRecord::Base.transaction do
      yield
      raise ActiveRecord::Rollback
    end
  end
end
