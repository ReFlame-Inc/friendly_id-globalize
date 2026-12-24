# frozen_string_literal: true

require_relative "test_helper"

class GlobalizeHistoryTest < Minitest::Test
  include FriendlyIdGlobalizeTestHelpers

  def test_non_globalize_model_with_history_saves_cleanly_without_globalize_interference
    transaction do
      assert_equal FriendlyId::History::FinderMethods, PlainHistoryItem.friendly_id_config.finder_methods
      assert_equal :destroy, PlainHistoryItem.friendly_id_config.dependent_value

      first = PlainHistoryItem.create!(name: "Plain Item")
      assert_equal "plain-item", first.slug
      assert_equal first, PlainHistoryItem.friendly.find("plain-item")

      first.update!(name: "Renamed Item", slug: nil)
      assert_equal "renamed-item", first.slug
      assert_equal first, PlainHistoryItem.friendly.find("plain-item")
      assert_equal first, PlainHistoryItem.friendly.find("renamed-item")

      second = PlainHistoryItem.create!(name: "Renamed Item")
      assert second.slug.start_with?("renamed-item-")
      refute_equal "renamed-item", second.slug

      second.update!(name: "Plain Item", slug: nil)
      assert second.slug.start_with?("plain-item-")
      refute_equal "plain-item", second.slug
    end
  end

  def test_clearing_en_slug_with_history_and_fallbacks_regenerates_from_en_base
    transaction do
      Globalize.fallbacks = {
        en: [:en, :es, :fr, :de],
        es: [:es, :en, :fr, :de],
        fr: [:fr, :en, :es, :de],
        de: [:de, :en, :es, :fr]
      }

      product = I18n.with_locale(:en) { Product.create!(name: "Running Shoes") }
      I18n.with_locale(:es) { product.update!(name: "Zapatillas Deportivas") }
      product.reload

      assert_equal "running-shoes", I18n.with_locale(:en) { product.slug }
      assert_equal "zapatillas-deportivas", I18n.with_locale(:es) { product.slug }

      # Clearing :en slug must regenerate from :en name, NOT copy :es fallback slug
      I18n.with_locale(:en) { product.update!(slug: nil) }
      product.reload
      assert_equal "running-shoes", I18n.with_locale(:en) { product.slug }
      assert_equal "zapatillas-deportivas", I18n.with_locale(:es) { product.slug }

      I18n.with_locale(:en) { product.update!(name: "Trail Shoes", slug: "") }
      product.reload
      assert_equal "trail-shoes", I18n.with_locale(:en) { product.slug }
      assert_equal "zapatillas-deportivas", I18n.with_locale(:es) { product.slug }
      assert_equal %w[running-shoes trail-shoes],
        FriendlyId::Slug.where(sluggable: product, locale: "en").pluck(:slug).sort
    end
  end

  def test_per_locale_slugs_across_multiple_locales_avoid_cross_locale_false_conflicts
    transaction do
      product = I18n.with_locale(:en) { Product.create!(name: "Running Shoes") }
      I18n.with_locale(:es) { product.update!(name: "Zapatillas Deportivas") }
      I18n.with_locale(:fr) { product.update!(name: "Chaussures de Course") }
      I18n.with_locale(:de) { product.update!(name: "Laufschuhe") }
      product.reload

      assert_equal "running-shoes", I18n.with_locale(:en) { product.slug }
      assert_equal "zapatillas-deportivas", I18n.with_locale(:es) { product.slug }
      assert_equal "chaussures-de-course", I18n.with_locale(:fr) { product.slug }
      assert_equal "laufschuhe", I18n.with_locale(:de) { product.slug }

      # Same slug in a different locale must NOT conflict with :en
      other_product = I18n.with_locale(:es) { Product.create!(name: "Running Shoes") }
      assert_equal "running-shoes", I18n.with_locale(:es) { other_product.slug }
    end
  end

  def test_chaining_where_and_merge_on_scope_for_slug_generator_preserves_locale_and_translation_scope
    transaction do
      en_only = I18n.with_locale(:en) { Product.create!(name: "English Jacket") }
      I18n.with_locale(:en) { en_only.update!(name: "English Coat", slug: nil) }

      es_active = I18n.with_locale(:es) { Product.create!(name: "Chaqueta Roja") }
      es_historic = I18n.with_locale(:es) { Product.create!(name: "Abrigo Viejo") }
      I18n.with_locale(:es) { es_historic.update!(name: "Abrigo Nuevo", slug: nil) }

      es_migrated = I18n.with_locale(:es) { Product.create!(name: "Chaqueta Migrada") }
      FriendlyId::Slug.where(sluggable: es_migrated).delete_all

      candidate = I18n.with_locale(:es) { Product.create!(name: "Producto Candidato") }

      I18n.with_locale(:es) do
        base_scope = candidate.send(:scope_for_slug_generator)
        assert_includes base_scope.extending_values, FriendlyId::Globalize::LocaleOnlyScope
        assert base_scope.extending_values.any? { |mod| mod.is_a?(FriendlyId::Globalize::TranslationScope) }
        refute base_scope.instance_variable_defined?(:@_friendly_id_globalize_locale_only)
        refute base_scope.instance_variable_defined?(:@_friendly_id_globalize_translation_scope)

        filter_ids = [en_only.id, es_active.id, es_historic.id, es_migrated.id]
        chained_scopes = [
          base_scope.where(id: filter_ids),
          base_scope.merge(Product.where(id: filter_ids)),
          Product.where(id: filter_ids).merge(base_scope)
        ]

        chained_scopes.each do |scoped|
          assert_equal false, scoped.exists_by_friendly_id?("english-jacket")
          assert_equal false, scoped.exists_by_friendly_id?("english-coat")
          assert_equal true, scoped.exists_by_friendly_id?("chaqueta-roja")
          assert_equal true, scoped.exists_by_friendly_id?("abrigo-viejo")
          assert_equal true, scoped.exists_by_friendly_id?("chaqueta-migrada")
        end

        # Normal friendly lookups still resolve via fallbacks
        assert_equal true, Product.friendly.exists_by_friendly_id?("english-jacket")
        assert_equal true, Product.friendly.exists_by_friendly_id?("english-coat")
      end
    end
  end

  def test_detects_conflicts_against_records_with_zero_history_rows_and_against_historic_slugs
    transaction do
      migrated = Product.create!(name: "Legacy Lamp")
      FriendlyId::Slug.where(sluggable_id: migrated.id, sluggable_type: "Product").delete_all
      assert_empty FriendlyId::Slug.where(sluggable: migrated)

      renamed = Product.create!(name: "Historic Lamp")
      renamed.update!(name: "Modern Lamp", slug: nil)

      candidate = Product.create!(name: "Temporary Lamp")

      # Collides with migrated record that has ZERO friendly_id_slugs rows (upstream INNER JOIN bug)
      candidate.update!(name: "Legacy Lamp", slug: nil)
      refute_equal "legacy-lamp", candidate.slug
      assert candidate.slug.start_with?("legacy-lamp-")

      # Collides with another record's historic slug in the same locale
      candidate.update!(name: "Historic Lamp", slug: nil)
      refute_equal "historic-lamp", candidate.slug
      assert candidate.slug.start_with?("historic-lamp-")
    end
  end

  def test_allows_reversion_to_own_historic_slug
    transaction do
      product = Product.create!(name: "Original Mug")
      assert_equal "original-mug", product.slug

      product.update!(name: "Updated Mug", slug: nil)
      assert_equal "updated-mug", product.slug

      product.update!(name: "Original Mug", slug: nil)
      assert_equal "original-mug", product.slug

      assert_equal product, Product.friendly.find("original-mug")
      assert_equal product, Product.friendly.find("updated-mug")
    end
  end

  def test_prevents_explicit_slug_and_nested_translation_updates_from_stealing_historic_slug
    transaction do
      product1 = I18n.with_locale(:en) { Product.create!(name: "First Mug") }
      I18n.with_locale(:es) { product1.update!(name: "Taza Antigua") }
      old_es_slug = I18n.with_locale(:es) { product1.slug }
      assert_equal "taza-antigua", old_es_slug
      I18n.with_locale(:es) { product1.update!(name: "Taza Moderna", slug: nil) }

      product2 = I18n.with_locale(:en) { Product.create!(name: "Second Mug") }
      I18n.with_locale(:es) { product2.update!(name: "Otra Taza") }

      # Explicit slug update in :es must not steal product1's historic :es slug
      I18n.with_locale(:es) { product2.update!(slug: old_es_slug) }
      product2.reload
      product2_es_slug = I18n.with_locale(:es) { product2.slug }
      assert product2_es_slug.start_with?("#{old_es_slug}-")
      refute_equal old_es_slug, product2_es_slug
      I18n.with_locale(:es) do
        assert_equal product1, Product.friendly.find(old_es_slug)
        assert_equal product2, Product.friendly.find(product2_es_slug)
      end

      # Nested translations_attributes update (including mixed case) must also disambiguate
      product3 = I18n.with_locale(:en) { Product.create!(name: "Third Mug") }
      product3.update!(
        translations_attributes: [
          { locale: "es", name: "Tercera Taza", slug: "Taza-Antigua" }
        ]
      )
      product3.reload
      product3_es_slug = I18n.with_locale(:es) { product3.slug }
      assert product3_es_slug.start_with?("#{old_es_slug}-")
      refute_equal old_es_slug, product3_es_slug
      I18n.with_locale(:es) { assert_equal product1, Product.friendly.find(old_es_slug) }

      # Self-reversion via explicit slug update still succeeds with original historic slug
      I18n.with_locale(:es) { product1.update!(slug: old_es_slug) }
      product1.reload
      assert_equal old_es_slug, I18n.with_locale(:es) { product1.slug }

      # Non-conflicting custom casing in nested translation update stays untouched
      product2.update!(
        translations_attributes: [
          { locale: "pt-BR", name: "Produtos", slug: "pt-BR_link" }
        ]
      )
      product2.reload
      assert_equal "pt-BR_link", I18n.with_locale(:"pt-BR") { product2.slug }
    end
  end

  def test_deterministic_per_locale_finder_priority_and_find_by_friendly_id
    transaction do
      Globalize.fallbacks = { es: [:es, :en, :de], en: [:en, :es, :de], de: [:de, :en, :es] }

      product_a = I18n.with_locale(:en) { Product.create!(name: "Shared Hat") }
      product_b = I18n.with_locale(:es) { Product.create!(name: "Shared Hat") }
      I18n.with_locale(:es) { product_b.update!(name: "Sombrero Nuevo", slug: nil) }

      # In :es, :es history (product_b) MUST win over :en active translation (product_a)
      I18n.with_locale(:es) do
        assert_equal product_b, Product.friendly.find("shared-hat")
        assert_equal product_b, Product.friendly.find_by_friendly_id("shared-hat")
      end

      # In :de (fallbacks: [:de, :en, :es]), :en active translation (product_a) wins over :es history
      I18n.with_locale(:de) do
        assert_equal product_a, Product.friendly.find("shared-hat")
        assert_equal product_a, Product.friendly.find_by_friendly_id("shared-hat")
      end

      # After renaming product_a in :en, :en historic slug still beats :es historic slug in :de
      I18n.with_locale(:en) { product_a.update!(name: "Renamed Hat", slug: nil) }
      I18n.with_locale(:de) do
        assert_equal product_a, Product.friendly.find("shared-hat")
        assert_equal product_a, Product.friendly.find_by_friendly_id("shared-hat")
      end

      # Numeric PK handling: friendly.find / exists? accept PK, find_by_friendly_id rejects numeric PK
      assert_equal product_a, Product.friendly.find(product_a.id)
      assert_equal product_a, Product.friendly.find(product_a.id.to_s)
      assert_equal true, Product.friendly.exists?(product_a.id)
      assert_equal true, Product.friendly.exists?(product_a.id.to_s)
      assert_raises(ActiveRecord::RecordNotFound) do
        Product.friendly.find_by_friendly_id(product_a.id)
      end
    end
  end

  def test_bcp47_locales_persisted_and_resolved_per_locale
    transaction do
      Globalize.fallbacks = {
        en: [:en],
        "pt-BR": [:"pt-BR", :en],
        "zh-CN": [:"zh-CN", :en],
        "es-MX": [:"es-MX", :en]
      }

      product = I18n.with_locale(:en) { Product.create!(name: "Global Hat") }
      {
        "pt-BR": "Chapeu Global",
        "zh-CN": "quanqiu-mao",
        "es-MX": "Gorra Global"
      }.each do |locale, localized_name|
        I18n.with_locale(locale) { product.update!(name: localized_name) }
      end

      slug_locales = FriendlyId::Slug.where(sluggable: product).pluck(:locale).sort
      assert_equal %w[en es-MX pt-BR zh-CN], slug_locales

      I18n.with_locale(:"pt-BR") { product.update!(name: "Chapeu Novo", slug: nil) }
      I18n.with_locale(:"zh-CN") { product.update!(name: "xin-maozi", slug: nil) }

      assert_equal %w[chapeu-global chapeu-novo],
        FriendlyId::Slug.where(sluggable: product, locale: "pt-BR").pluck(:slug).sort
      assert_equal %w[quanqiu-mao xin-maozi],
        FriendlyId::Slug.where(sluggable: product, locale: "zh-CN").pluck(:slug).sort

      I18n.with_locale(:"pt-BR") do
        assert_equal product, Product.friendly.find("chapeu-global")
        assert_equal product, Product.friendly.find("chapeu-novo")
      end

      I18n.with_locale(:"zh-CN") do
        assert_equal product, Product.friendly.find("quanqiu-mao")
        assert_equal product, Product.friendly.find("xin-maozi")
      end
    end
  end

  def test_does_not_fabricate_untouched_or_partial_translation_slugs
    transaction do
      product = I18n.with_locale(:en) { Product.create!(name: "Wool Coat") }

      # Updating non-translated column in :de must not fabricate a :de translation or history
      I18n.with_locale(:de) { product.update!(position: 99) }
      product.reload
      assert_equal ["en"], product.translations.pluck(:locale)
      assert_empty FriendlyId::Slug.where(sluggable: product, locale: "de")

      # Updating non-base translated attribute in :de (blank name) must not fabricate :de slug from :en fallback
      I18n.with_locale(:de) { product.update!(description: "Warm") }
      product.reload
      de_translation = product.translation_for(:de, false)
      refute_nil de_translation
      assert_equal "Warm", de_translation.description
      assert_nil de_translation.name
      assert_nil de_translation.slug
      assert_empty FriendlyId::Slug.where(sluggable: product, locale: "de")

      # Same via nested translations_attributes for :fr
      product.update!(translations_attributes: [{ locale: "fr", description: "Chaud" }])
      product.reload
      fr_translation = product.translation_for(:fr, false)
      refute_nil fr_translation
      assert_nil fr_translation.name
      assert_nil fr_translation.slug
      assert_empty FriendlyId::Slug.where(sluggable: product, locale: "fr")

      # Once :de name is provided, :de slug and history are generated cleanly
      I18n.with_locale(:de) { product.update!(name: "Wollmantel") }
      product.reload
      assert_equal "wollmantel", I18n.with_locale(:de) { product.slug }
      assert_equal ["wollmantel"], FriendlyId::Slug.where(sluggable: product, locale: "de").pluck(:slug)
    end
  end

  def test_regenerates_slug_from_nested_translations_attributes_after_reading_cached_translation
    transaction do
      product = I18n.with_locale(:en) { Product.create!(name: "Blue Cup") }
      I18n.with_locale(:es) { product.update!(name: "Taza Azul") }
      product.reload

      assert_equal "Taza Azul", I18n.with_locale(:es) { product.name }
      es_translation = product.translations.find_by!(locale: "es")

      product.update!(
        translations_attributes: [
          { id: es_translation.id, locale: "es", name: "Taza Roja", slug: "" }
        ]
      )
      product.reload

      assert_equal "taza-roja", I18n.with_locale(:es) { product.slug }
      I18n.with_locale(:es) do
        assert_equal product, Product.friendly.find("taza-roja")
        assert_equal product, Product.friendly.find("taza-azul")
      end
    end
  end

  def test_friendly_exists_for_migrated_records_and_historic_slugs
    transaction do
      migrated = I18n.with_locale(:en) { Product.create!(name: "Migrated Boots") }
      FriendlyId::Slug.where(sluggable: migrated).delete_all
      assert_empty FriendlyId::Slug.where(sluggable: migrated)

      renamed = I18n.with_locale(:en) { Product.create!(name: "Old Boots") }
      I18n.with_locale(:en) { renamed.update!(name: "New Boots", slug: nil) }

      I18n.with_locale(:en) do
        assert_equal true, Product.friendly.exists?("migrated-boots")
        assert_equal true, Product.friendly.exists?("old-boots")
        assert_equal true, Product.friendly.exists?("new-boots")
        assert_equal false, Product.friendly.exists?("nonexistent-boots")
      end

      I18n.with_locale(:es) do
        assert_equal true, Product.friendly.exists?("migrated-boots")
        assert_equal true, Product.friendly.exists?("old-boots")
        assert_equal false, Product.friendly.exists?("nonexistent-boots")
      end
    end
  end

  def test_distinct_and_with_translations_scopes_avoid_invalid_distinct_order_by_sql
    transaction do
      product = I18n.with_locale(:en) { Product.create!(name: "Vintage Scarf") }
      I18n.with_locale(:de) { product.update!(name: "Alter Schal") }
      I18n.with_locale(:de) { product.update!(name: "Neuer Schal", slug: nil) }

      queries = []
      callback = ->(_name, _started, _finished, _unique_id, payload) do
        queries << payload[:sql] if payload[:sql]
      end

      I18n.with_locale(:de) do
        ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
          assert_equal product, Product.distinct.friendly.find("alter-schal")
          assert_equal product, Product.with_translations(:de, :en).friendly.find("alter-schal")
        end

        assert_nil Product.where.not(id: product.id).friendly.find("alter-schal", allow_nil: true)
      end

      invalid_queries = queries.select do |sql|
        sql.match?(/SELECT\s+DISTINCT\b.*ORDER\s+BY\b.*friendly_id_slugs/im)
      end
      assert_empty invalid_queries
    end
  end

  def test_reverse_module_order_and_reinvocation
    transaction do
      assert_equal FriendlyId::Globalize::History::FinderMethods, ReverseOrderRecord.friendly_id_config.finder_methods

      ReverseOrderRecord.friendly_id :title, use: [:globalize, :history]
      assert_equal FriendlyId::Globalize::History::FinderMethods, ReverseOrderRecord.friendly_id_config.finder_methods

      first = I18n.with_locale(:en) { ReverseOrderRecord.create!(title: "Alpha") }
      I18n.with_locale(:es) { first.update!(title: "Alfa") }
      I18n.with_locale(:es) { first.update!(title: "Alfa Dos", slug: nil) }

      I18n.with_locale(:es) do
        assert_equal first, ReverseOrderRecord.friendly.find("alfa")
        assert_equal first, ReverseOrderRecord.friendly.find("alfa-dos")
      end

      second = I18n.with_locale(:en) { ReverseOrderRecord.create!(title: "Beta") }
      second.update!(title: "Alpha", slug: nil)
      assert second.slug.start_with?("alpha-")
      refute_equal "alpha", second.slug
    end
  end

  def test_custom_slug_column_permalink_with_history_and_globalize
    transaction do
      record = I18n.with_locale(:en) { CustomPermalinkHistoryRecord.create!(title: "Shoes") }
      I18n.with_locale(:es) { record.update!(title: "Zapatos") }
      I18n.with_locale(:es) { record.update!(title: "Calzado", permalink: nil) }

      assert_equal "shoes", I18n.with_locale(:en) { record.permalink }
      assert_equal "calzado", I18n.with_locale(:es) { record.permalink }

      I18n.with_locale(:es) do
        assert_equal record, CustomPermalinkHistoryRecord.friendly.find("zapatos")
        assert_equal record, CustomPermalinkHistoryRecord.friendly.find("calzado")
        assert_equal record, CustomPermalinkHistoryRecord.friendly.find("shoes")
      end
    end
  end

  def test_finders_globalize_and_history_direct_model_find
    transaction do
      record = I18n.with_locale(:en) { FindersHistoryRecord.create!(title: "Direct Find") }
      I18n.with_locale(:en) { record.update!(title: "Direct Find V2", slug: nil) }

      I18n.with_locale(:es) do
        assert_equal record, FindersHistoryRecord.find("direct-find")
        assert_equal record, FindersHistoryRecord.find("direct-find-v2")

        candidate = FindersHistoryRecord.create!(title: "Otro")
        scope = candidate.send(:scope_for_slug_generator)
        assert_equal false, scope.where(id: record.id).exists_by_friendly_id?("direct-find-v2")
        assert_equal false, FindersHistoryRecord.where(id: record.id).merge(scope).exists_by_friendly_id?("direct-find-v2")
      end
    end
  end

  def test_scoped_history_and_globalize
    transaction do
      tenant_one = I18n.with_locale(:en) { ScopedHistoryRecord.create!(tenant_id: 1, title: "Shared") }
      tenant_two = I18n.with_locale(:en) { ScopedHistoryRecord.create!(tenant_id: 2, title: "Shared") }
      tenant_one_dup = I18n.with_locale(:en) { ScopedHistoryRecord.create!(tenant_id: 1, title: "Shared") }

      assert_equal "shared", tenant_one.slug
      assert_equal "shared", tenant_two.slug
      assert tenant_one_dup.slug.start_with?("shared-")
      refute_equal "shared", tenant_one_dup.slug
    end
  end

  def test_migration_adds_locale_column_with_limit_16_and_reverts_cleanly
    migration_file = File.expand_path("../lib/friendly_id/migration.rb", __dir__)
    require migration_file unless defined?(AddLocaleToFriendlyIdSlugs)

    conn = ActiveRecord::Base.connection
    conn.drop_table :friendly_id_slugs, if_exists: true
    conn.create_table :friendly_id_slugs do |t|
      t.string   :slug,           null: false
      t.integer  :sluggable_id,   null: false
      t.string   :sluggable_type, limit: 50
      t.string   :scope
      t.datetime :created_at
    end
    conn.add_index :friendly_id_slugs, [:sluggable_type, :sluggable_id]
    conn.add_index :friendly_id_slugs, [:slug, :sluggable_type], length: { slug: 140, sluggable_type: 50 }
    conn.add_index :friendly_id_slugs, [:slug, :sluggable_type, :scope],
      length: { slug: 70, sluggable_type: 50, scope: 70 }, unique: true

    AddLocaleToFriendlyIdSlugs.migrate(:up)

    locale_column = conn.columns(:friendly_id_slugs).find { |col| col.name == "locale" }
    refute_nil locale_column
    assert_equal 16, locale_column.limit

    indexes = conn.indexes(:friendly_id_slugs)
    unique_idx = indexes.find { |idx| idx.name == "index_friendly_id_slugs_uniqueness" }
    refute_nil unique_idx
    assert_equal true, unique_idx.unique
    assert_equal %w[slug sluggable_type scope locale], unique_idx.columns

    # Verify BCP-47 locales can be stored and reverted
    AddLocaleToFriendlyIdSlugs.migrate(:down)
    refute conn.column_exists?(:friendly_id_slugs, :locale)
  ensure
    # Restore schema with locale column for any subsequent tests
    unless conn.column_exists?(:friendly_id_slugs, :locale)
      AddLocaleToFriendlyIdSlugs.migrate(:up)
    end
    FriendlyId::Slug.reset_column_information
  end
end
