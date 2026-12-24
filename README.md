# FriendlyId Globalize

[Globalize](https://github.com/globalize/globalize) support for
[FriendlyId](https://github.com/norman/friendly_id).

> **ReFlame-Inc Hardened Fork (Rails 8.0+ / Ruby 4.0 / FriendlyId 5.x / Globalize 7.x+)**
>
> This fork hardens `friendly_id-globalize` for modern Rails and fixes several upstream bugs:
> - **No global `FriendlyId::History` monkey-patch**: Removed `lib/friendly_id/history.rb` and introduced a scoped `FriendlyId::Configuration#use` prepend so `FriendlyId::Globalize::History` only activates on models using both `:globalize` and `:history`, leaving non-Globalize `:history` models untouched.
> - **Relation-safe locale scoping**: Uses `ActiveRecord::Relation#extending` (`LocaleOnlyScope` / `TranslationScope`) instead of fragile relation instance variables, preserving locale-only uniqueness across `.where` and `.merge` chains.
> - **Raw translation reads**: Reads Globalize's stash / raw translation attributes so clearing a locale's slug regenerates from that locale's base (rather than fallback locales) and never fabricates translations for untouched locales.
> - **Deterministic per-locale finders & conflict checks**: Resolves slugs in strict priority order (current locale translation -> current locale history -> configured fallback locales), detects conflicts against records without `friendly_id_slugs` rows, resolves explicit slug conflicts, and avoids invalid `SELECT DISTINCT ... ORDER BY` SQL on PostgreSQL.
> - **Full addon & BCP-47 support**: Supports custom `slug_column`, `:finders`, `:scoped`, any `:use` module ordering, and `limit: 16` `locale` columns for BCP-47 locales (`zh-CN`, `pt-BR`, `es-MX`).

### Installation

```ruby
gem "friendly_id-globalize", github: "ReFlame-Inc/friendly_id-globalize"
```

```sh
rails generate friendly_id_globalize
rails db:migrate
```

### Translating Slugs Using Globalize

The `FriendlyId::Globalize` module lets you use
[Globalize](https://github.com/globalize/globalize) to translate slugs.

Your model's translation table must include the slug column (default `slug`, or
a custom `slug_column:`), and your model must declare it as translated with
Globalize before calling `friendly_id`:

```ruby
class Post < ActiveRecord::Base
  translates :title, :slug
  extend FriendlyId
  friendly_id :title, use: :globalize
end
```

To enable per-locale slug history as well, combine `:globalize` and `:history`
(in either order):

```ruby
class Post < ActiveRecord::Base
  translates :title, :slug
  extend FriendlyId
  friendly_id :title, use: [:history, :globalize]
end
```

Non-Globalize models using `use: :history` continue to use official
`FriendlyId::History` unmodified.

### Finds

Finds take the current locale and configured Globalize fallbacks into
consideration:

```ruby
I18n.locale = :it
Post.friendly.find("guerre-stellari")
I18n.locale = :en
Post.friendly.find("star-wars")
```

To find a slug by an explicit locale, perform the find inside a block passed to
`I18n.with_locale`:

```ruby
I18n.with_locale(:it) { Post.friendly.find("guerre-stellari") }
```

### Creating Records

When new records are created, slugs are generated only for locales present on
the record (never fabricating translations for untouched locales).

### Translating Slugs

To translate an existing record's friendly_id, use
`FriendlyId::Globalize#set_friendly_id`. This ensures that the slug is properly
escaped, transliterated, and sequenced:

```ruby
post = Post.create!(title: "Star Wars")
post.set_friendly_id("Guerre stellari", :it)
post.save!
```

If you omit the locale argument, `FriendlyId::Globalize` uses the current
Globalize locale:

```ruby
I18n.with_locale(:it) { post.set_friendly_id("Guerre stellari") }
```
