require "test_helper"

class CoverTextTest < ActiveSupport::TestCase
  class CoverTextWithWords < CoverText
    private
      def recognize(file)
        raise "OCR expects a sanitized PNG" unless file.read(8) == "\x89PNG\r\n\x1A\n".b

        [
          [ 1, 1, 60, 97, "River" ],
          [ 1, 2, 60, 98, "Glass" ],
          [ 2, 1, 45, 99, "Horizon" ],
          [ 3, 1, 54, 44, "Noise" ],
          [ 4, 1, 32, 92, "river glass" ],
          [ 5, 1, 30, 93, "Directions" ],
          [ 6, 1, 29, 93, "Mono" ],
          [ 7, 1, 8, 72, "Small print" ],
          [ 8, 1, 30, 93, "1967" ]
        ].map do |line, word, height, confidence, text|
          [ 5, 1, 1, 1, line, word, 0, 0, 50, height, confidence, text ].join("\t")
        end.join("\n")
      end
  end

  test "prepares OCR input and uses the strongest distinct visible text" do
    cover = StringIO.new(Vips::Image.black(30, 20).write_to_buffer(".webp"))
    assert_equal [ "River Glass", "Horizon", "Directions", "Mono" ], CoverTextWithWords.new.read(cover)
  end
end
