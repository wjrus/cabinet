require "io/console"

namespace :catalog do
  desc "Create an administrator or reset their password"
  task admin: :environment do
    email = ENV["EMAIL"].to_s.strip
    abort "Set EMAIL to the administrator's email address." if email.blank?
    abort "Run this command in an interactive terminal." unless IO.console

    print "Password (at least 12 characters): "
    password = IO.console.noecho(&:gets)&.chomp
    puts
    abort "A password is required." if password.blank?
    print "Confirm password: "
    confirmation = IO.console.noecho(&:gets)&.chomp
    puts

    account = CatalogAccount.find_or_initialize_by(email: email)
    account.assign_attributes(password: password, password_confirmation: confirmation)
    abort account.errors.full_messages.join("\n") unless account.save
    puts "Administrator password saved."
  end
end
