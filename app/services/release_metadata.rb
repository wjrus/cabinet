require "date"

module ReleaseMetadata
  def self.date(value)
    match = /\A(\d{4})(?:-(\d{2})(?:-(\d{2}))?)?\z/.match(value.to_s.strip)
    return unless match

    year, month, day = match.captures
    return if year == "0000"
    return year if month.nil? || (month == "00" && (day.nil? || day == "00"))
    return unless month.to_i.between?(1, 12)
    return "#{year}-#{month}" if day.nil? || day == "00"

    match[0] if Date.valid_date?(year.to_i, month.to_i, day.to_i)
  end
end
