require "test_helper"

class DiscogsCollectionImportTest < ActiveSupport::TestCase
  EXPORT_HEADERS = [ "Catalog#", "Artist", "Title", "Label", "Format", "Rating", "Released", "release_id",
                     "CollectionFolder", "Date Added", "Collection Notes" ].freeze

  setup do
    @owner = CatalogAccount.create!(email: "import-owner@example.org", password: "example import password")
    @collection = @owner.collections.create!(name: "Sample record library", preset: :vinyl)
    @service = DiscogsCollectionImport.new(@collection)
  end

  test "imports a UTF-8 BOM export with quoted fields and keeps release and pressing metadata" do
    format = '2xLP, Album, Red + 7", Single'
    io = StringIO.new("\uFEFF" + export([ sample_row(format: format, released: "1995-07-00") ], row_sep: "\r\n"))

    assert_equal({ created: 1, existing: 0, skipped: 0 }, @service.import(io))
    item = @collection.items.sole
    assert_equal "710012", item.discogs_release_id
    assert_equal "River, Glass", item.creator
    assert_equal "Wind & Wire", item.title
    assert_equal "12″ Vinyl", item.format
    assert_equal 1995, item.year
    assert_equal({ "label" => "Harbor Records", "catalog_number" => "HR-19", "pressing" => format,
      "release_date" => "1995-07", "disc_count" => "3" }, item.field_values)
    assert item.private_notes.blank?
    assert item.description.blank?
    assert_not item.cover.attached?
    assert_equal 1, @collection.reload.items_count
  end

  test "reimports up to the CSV multiplicity and leaves all existing copies untouched" do
    existing = @collection.items.create!(title: "Local title", discogs_release_id: "710012", private_notes: "Local shelf")
    another_collection = @owner.collections.create!(name: "Another record library", preset: :vinyl)
    another_collection.items.create!(title: "Different collection", discogs_release_id: "710013")
    data = export([ sample_row, sample_row, sample_row(release_id: "710013", format: '10", EP') ])

    assert_equal({ created: 2, existing: 1, skipped: 0 }, @service.import(StringIO.new(data)))
    assert_equal({ created: 0, existing: 3, skipped: 0 }, @service.import(StringIO.new(data)))
    assert_equal({ "710012" => 2, "710013" => 1 }, @collection.items.group(:discogs_release_id).count)
    assert_equal "10″ Vinyl", @collection.items.find_by!(discogs_release_id: "710013").format
    assert_equal "Local title", existing.reload.title
    assert_equal "Local shelf", existing.private_notes
    assert_empty existing.field_values
  end

  test "classifies matching media from the same export and skips mismatches before counting copies" do
    discs = @owner.collections.create!(name: "Sample disc library", preset: :compact_disc)
    @collection.items.create!(title: "Existing local reference", discogs_release_id: "710015")
    data = export([
      sample_row(release_id: "710012", format: 'Vinyl, 10", EP + CD, Album'),
      sample_row(release_id: "710015", format: "CD, EP"),
      sample_row(release_id: "710016", format: "2xCD, Album + Box Set"),
      sample_row(release_id: "710017", format: "CDr, Promo"),
      sample_row(release_id: "710018", format: "Vinyl, Promo"),
      sample_row(release_id: "710019", format: "LP, Album + Box Set")
    ])

    assert_equal({ created: 3, existing: 0, skipped: 3 }, @service.import(StringIO.new(data)))
    assert_equal "10″ Vinyl", @collection.items.find_by!(discogs_release_id: "710012").format
    assert_empty @collection.items.find_by!(discogs_release_id: "710018").format
    assert_equal "Existing local reference", @collection.items.find_by!(discogs_release_id: "710015").title

    disc_service = DiscogsCollectionImport.new(discs)
    assert_equal({ created: 4, existing: 0, skipped: 2 }, disc_service.import(StringIO.new(data)))
    assert_equal({ "710012" => "Album", "710015" => "EP", "710016" => "Box Set", "710017" => "Other CD" },
      discs.items.pluck(:discogs_release_id, :format).to_h)
    assert discs.items.all? { |item| (item.field_values.keys & %w[release_date disc_count]).empty? }
    assert_equal({ created: 0, existing: 4, skipped: 2 }, disc_service.import(StringIO.new(data)))
  end

  test "counts only vinyl media in bundles and keeps known release date precision" do
    data = export([
      sample_row(format: '2 × Vinyl, 10", EP + 7", Single + 3xCD, Album + Box Set', released: "1996-07-05"),
      sample_row(release_id: "710013", format: '12", Single', released: "1997-00-00"),
      sample_row(release_id: "710014", format: "LP, Album", released: "1998-07")
    ])

    assert_equal({ created: 3, existing: 0, skipped: 0 }, @service.import(StringIO.new(data)))
    assert_equal [
      [ "10″ Vinyl", "3", "1996-07-05" ],
      [ "12″ Vinyl", "1", "1997" ],
      [ "12″ Vinyl", "1", "1998-07" ]
    ], @collection.items.order(:discogs_release_id).map { |item| [ item.format, *item.field_values.values_at("disc_count", "release_date") ] }
  end

  test "unknown vinyl quantities and invalid dates leave the optional fields blank" do
    data = export([
      sample_row(format: '0xLP, Album + 7", Single', released: "1996-01-32"),
      sample_row(release_id: "710013", format: "99999999999999999999xVinyl, LP", released: "1997-13-00")
    ])

    assert_equal({ created: 2, existing: 0, skipped: 0 }, @service.import(StringIO.new(data)))
    assert_equal [ 1996, 1997 ], @collection.items.order(:year).pluck(:year)
    assert @collection.items.all? { |item| (item.field_values.keys & %w[release_date disc_count]).empty? }
  end

  test "skips digital or malformed records without exposing ignored fields" do
    data = export([
      sample_row(format: "File, FLAC"),
      sample_row(release_id: "010012"),
      sample_row(release_id: "1.23E+5"),
      sample_row(title: ""),
      sample_row(release_id: "710014", format: '12", Single', released: "0")
    ])

    assert_equal({ created: 1, existing: 0, skipped: 4 }, @service.import(StringIO.new(data)))
    item = @collection.items.sole
    assert_equal "12″ Vinyl", item.format
    assert_nil item.year
  end

  test "does not store pressing data in archived fields" do
    @collection.update!(schema_fields: @collection.schema_fields.map { |field| field.merge("archived" => field["key"] == "label") })

    assert_equal({ created: 1, existing: 0, skipped: 0 }, @service.import(StringIO.new(export([ sample_row ]))))
    assert_not @collection.items.sole.field_values.key?("label")
  end

  test "rejects missing files, invalid headers, oversized inputs, and invalid encoding" do
    inputs = [
      nil, StringIO.new("Title,release_id\nTitle,1\n"),
      StringIO.new("Title,Format,release_id,Release_ID\n"),
      StringIO.new("x" * (DiscogsCollectionImport::MAX_BYTES + 1)),
      StringIO.new("Title,Format,release_id\n\xFF,LP,1\n".b)
    ]
    inputs.each { |io| assert_raises(DiscogsCollectionImport::Invalid) { @service.import(io) } }
    assert_empty @collection.items
  end

  test "checks the whole CSV before changing items" do
    malformed = export([ sample_row ]) + "\"unclosed"
    data = "Title,Format,release_id\n" + "Sample LP,LP,100\n" * (DiscogsCollectionImport::MAX_ROWS + 1)

    assert_raises(DiscogsCollectionImport::Invalid) { @service.import(StringIO.new(malformed)) }
    assert_raises(DiscogsCollectionImport::Invalid) { @service.import(StringIO.new(data)) }
    assert_empty @collection.items
  end

  private
    def export(rows, row_sep: "\n")
      CSV.generate(row_sep: row_sep) do |csv|
        csv << EXPORT_HEADERS
        rows.each { |row| csv << row }
      end
    end

    def sample_row(format: "LP, Album", released: "1995", release_id: "710012", title: "Wind & Wire")
      [ "HR-19", "River, Glass", title, "Harbor Records", format, 4, released, release_id,
        "Sample Folder", "2026-01-01", "Private import fixture" ]
    end
end
