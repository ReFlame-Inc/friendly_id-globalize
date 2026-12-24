# frozen_string_literal: true

require_relative "test_helper"

class GlobalizeTest < Minitest::Test
  include FriendlyIdGlobalizeTestHelpers

  # --- Upstream friendly_id-globalize test cases ---

  def test_should_have_a_value_for_friendly_id_after_creation
    transaction do
      article = I18n.with_locale(:de) { Article.create!(title: "Der Herbst des Einsamen") }
      refute_nil article.friendly_id
      assert_equal "der-herbst-des-einsamen", I18n.with_locale(:de) { article.friendly_id }
    end
  end

  def test_should_find_slug_in_current_locale_if_locale_is_set_otherwise_in_default_locale
    transaction do
      Globalize.fallbacks = { en: [:en, :de], de: [:de, :en] }
      article_en = I18n.with_locale(:en) { Article.create!(title: "a title") }
      article_de = I18n.with_locale(:de) { Article.create!(title: "titel") }

      I18n.with_locale(:de) do
        assert_equal article_de, Article.friendly.find("titel")
        assert_equal article_en, Article.friendly.find("a-title")
      end
    end
  end

  def test_should_set_friendly_id_for_locale
    transaction do
      article = Article.create!(title: "War and Peace")
      article.set_friendly_id("Guerra y paz", :es)
      article.set_friendly_id("Guerra e pace", :it)
      article.save!

      found_article = Article.friendly.find("war-and-peace")
      assert_equal "guerra-y-paz", I18n.with_locale(:es) { found_article.friendly_id }
      assert_equal "war-and-peace", I18n.with_locale(:en) { found_article.friendly_id }
      assert_equal "guerra-e-pace", I18n.with_locale(:it) { found_article.friendly_id }
    end
  end

  def test_should_set_all_friendly_ids_for_each_nested_translation
    transaction do
      article = Article.create!(translations_attributes: {
        xx: { title: "Guerra e pace", locale: "it" },
        yy: { title: "Guerre et paix", locale: "fr" },
        zz: { title: "Guerra y paz", locale: "es" }
      })

      assert_equal "guerra-e-pace", I18n.with_locale(:it) { article.friendly_id }
      assert_equal "guerre-et-paix", I18n.with_locale(:fr) { article.friendly_id }
      assert_equal "guerra-y-paz", I18n.with_locale(:es) { article.friendly_id }
    end
  end

  def test_record_returned_by_friendly_id_should_have_all_translations
    transaction do
      I18n.with_locale(:en) do
        article = Article.create!(title: "a title")
        Globalize.with_locale(:de) { article.update!(title: "ein titel") }
        article_by_friendly_id = Article.friendly.find("a-title")
        article.translations.each do |translation|
          assert_includes article_by_friendly_id.translations, translation
        end
      end
    end
  end

  # --- Hardened Globalize-only behavior ---

  def test_raises_when_used_on_model_without_translates
    error = assert_raises(RuntimeError) do
      Class.new(ActiveRecord::Base) do
        self.table_name = "articles"
        extend FriendlyId
        friendly_id :name, use: :globalize
      end
    end
    assert_match(/Globalize/, error.message)
  end

  def test_generates_per_locale_slugs_without_fabricating_untouched_locales
    transaction do
      article = I18n.with_locale(:en) { Article.create!(title: "Hello World") }
      assert_equal "hello-world", I18n.with_locale(:en) { article.my_slug }
      assert_equal ["en"], article.translations.pluck(:locale)

      I18n.with_locale(:es) { article.update!(title: "Hola Mundo") }
      article.reload
      assert_equal "hello-world", I18n.with_locale(:en) { article.my_slug }
      assert_equal "hola-mundo", I18n.with_locale(:es) { article.my_slug }
      assert_equal %w[en es], article.translations.pluck(:locale).sort

      # Updating a non-translated column in :de must NOT fabricate a :de translation
      I18n.with_locale(:de) { article.update!(position: 42) }
      article.reload
      assert_equal %w[en es], article.translations.pluck(:locale).sort
    end
  end

  def test_clearing_en_slug_regenerates_from_en_base_not_es_fallback
    transaction do
      Globalize.fallbacks = {
        en: [:en, :es, :fr, :de],
        es: [:es, :en, :fr, :de],
        fr: [:fr, :en, :es, :de],
        de: [:de, :en, :es, :fr]
      }

      article = I18n.with_locale(:en) { Article.create!(title: "English Title") }
      I18n.with_locale(:es) { article.update!(title: "Titulo Espanol") }
      article.reload

      assert_equal "english-title", I18n.with_locale(:en) { article.my_slug }
      assert_equal "titulo-espanol", I18n.with_locale(:es) { article.my_slug }

      # Clear :en slug to nil with fallbacks [:en, :es, :fr, :de] — must regenerate from :en base
      I18n.with_locale(:en) { article.update!(my_slug: nil) }
      article.reload
      assert_equal "english-title", I18n.with_locale(:en) { article.my_slug }
      assert_equal "titulo-espanol", I18n.with_locale(:es) { article.my_slug }

      # Update :en title and clear :en slug to "" — must regenerate from new :en title, not :es fallback
      I18n.with_locale(:en) { article.update!(title: "Fresh English Title", my_slug: "") }
      article.reload
      assert_equal "fresh-english-title", I18n.with_locale(:en) { article.my_slug }
      assert_equal "titulo-espanol", I18n.with_locale(:es) { article.my_slug }
    end
  end

  def test_avoids_cross_locale_false_conflicts_while_disambiguating_same_locale_duplicates
    transaction do
      en_article = I18n.with_locale(:en) { Article.create!(title: "Camera") }
      es_article = I18n.with_locale(:es) { Article.create!(title: "Camera") }
      en_duplicate = I18n.with_locale(:en) { Article.create!(title: "Camera") }

      assert_equal "camera", I18n.with_locale(:en) { en_article.my_slug }
      assert_equal "camera", I18n.with_locale(:es) { es_article.my_slug }
      en_dup_slug = I18n.with_locale(:en) { en_duplicate.my_slug }
      assert en_dup_slug.start_with?("camera-"), "expected disambiguated slug, got #{en_dup_slug.inspect}"
      refute_equal "camera", en_dup_slug
    end
  end

  def test_chaining_where_and_merge_on_scope_for_slug_generator_preserves_locale_only_uniqueness
    transaction do
      en_only = I18n.with_locale(:en) { Article.create!(title: "English Camera", position: 1) }
      es_same = I18n.with_locale(:es) { Article.create!(title: "Camara Local", position: 1) }
      candidate = I18n.with_locale(:es) { Article.create!(title: "Candidato", position: 2) }

      I18n.with_locale(:es) do
        base_scope = candidate.send(:scope_for_slug_generator)
        assert_includes base_scope.extending_values, FriendlyId::Globalize::LocaleOnlyScope
        refute base_scope.instance_variable_defined?(:@_friendly_id_globalize_locale_only)

        chained_scopes = [
          base_scope.where(position: 1),
          base_scope.merge(Article.where(position: 1)),
          Article.where(position: 1).merge(base_scope)
        ]

        chained_scopes.each do |scoped|
          assert_equal false, scoped.exists_by_friendly_id?("english-camera")
          assert_equal true, scoped.exists_by_friendly_id?("camara-local")
        end

        # Normal friendly lookups still respect configured fallbacks
        assert_equal true, Article.friendly.exists_by_friendly_id?("english-camera")
        assert_equal en_only, Article.friendly.find("english-camera")
        assert_equal es_same, Article.friendly.find("camara-local")
      end
    end
  end

  def test_resolves_friendly_find_and_find_by_friendly_id_deterministically
    transaction do
      Globalize.fallbacks = { en: [:en, :es, :de], es: [:es, :en, :de], de: [:de, :en, :es] }

      en_only = I18n.with_locale(:en) { Article.create!(title: "Shared Slug") }
      I18n.with_locale(:de) { en_only.update!(title: "Deutscher Titel") }
      es_match = I18n.with_locale(:es) { Article.create!(title: "Shared Slug") }

      I18n.with_locale(:es) do
        assert_equal es_match, Article.friendly.find("shared-slug")
        assert_equal es_match, Article.friendly.find_by_friendly_id("shared-slug")
        assert_equal true, Article.friendly.exists?("shared-slug")
      end

      I18n.with_locale(:de) do
        # :de has no "shared-slug"; fallback order is [:de, :en, :es], so :en wins over :es
        found = Article.friendly.find("shared-slug")
        assert_equal en_only, found
        assert_equal en_only, Article.friendly.find_by_friendly_id("shared-slug")
        assert_equal [:de, :en], found.translations.map(&:locale).sort
        assert_equal true, Article.friendly.exists?("shared-slug")
        assert_equal false, Article.friendly.exists?("missing-slug")
      end

      # Numeric PK lookup works via friendly.find, but find_by_friendly_id rejects numeric PK
      assert_equal en_only, Article.friendly.find(en_only.id)
      assert_equal en_only, Article.friendly.find(en_only.id.to_s)
      assert_raises(ActiveRecord::RecordNotFound) do
        Article.friendly.find_by_friendly_id(en_only.id)
      end
    end
  end
end
