require "tempfile"
require "timeout"

class CoverText
  class Unavailable < StandardError; end

  MAX_PHRASES = 4
  MAX_PHRASE_LENGTH = 80
  OUTPUT_LIMIT = 256.kilobytes
  OCR_TIMEOUT = 8
  MIN_CONFIDENCE = 45

  def self.read(io)
    new.read(io)
  end

  def read(io)
    image = Vips::Image.thumbnail_buffer(io.read, 1_600, height: 1_600, size: :down)
    image = image.flatten(background: [ 255 ]) if image.has_alpha?
    image = image.colourspace(:b_w)
    Tempfile.create([ "cabinet-cover", ".png" ]) do |file|
      file.binmode
      file.write(image.write_to_buffer(".png", keep: :none))
      file.rewind
      phrases(recognize(file))
    end
  rescue Vips::Error, SystemCallError
    raise Unavailable
  end

  private
    def recognize(image)
      IO.pipe do |reader, writer|
        pid = Process.spawn(
          { "OMP_THREAD_LIMIT" => "1" },
          "tesseract", "stdin", "stdout", "-l", "eng", "--psm", "11", "tsv",
          in: image, out: writer, err: File::NULL, pgroup: true
        )
        writer.close

        Timeout.timeout(OCR_TIMEOUT, Unavailable) do
          output = reader.read(OUTPUT_LIMIT + 1)
          raise Unavailable if output.bytesize > OUTPUT_LIMIT

          _, status = Process.wait2(pid)
          pid = nil
          raise Unavailable unless status.success?

          output
        end
      ensure
        stop_process(pid) if pid
      end
    end

    def stop_process(pid)
      Process.kill("KILL", -pid)
    rescue Errno::ESRCH
      nil
    ensure
      begin
        Process.wait(pid)
      rescue Errno::ECHILD
        nil
      end
    end

    def phrases(tsv)
      lines = Hash.new { |hash, key| hash[key] = [] }
      tsv.scrub.each_line do |row|
        level, page, block, paragraph, line, _word, _left, _top, _width, height, confidence, text = row.strip.split("\t", 12)
        next unless level == "5" && text.present? && confidence.to_f >= MIN_CONFIDENCE

        lines[[ page, block, paragraph, line ]] << [ text, height.to_i * confidence.to_f ]
      end

      scored = lines.values.filter_map do |words|
        text = words.map(&:first).join(" ").squish
        next unless text.match?(/[[:alpha:]][[:alnum:]]/) && text.length <= MAX_PHRASE_LENGTH

        [ text, words.sum(&:last) / words.length ]
      end
      scored.sort_by { |_, score| -score }.map(&:first).uniq(&:downcase).first(MAX_PHRASES)
    end
end
