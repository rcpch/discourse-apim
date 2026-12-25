# frozen_string_literal: true

module DiscourseApim
  # Who's been invited to have these keys, and who your team could invite to have the rest
  class Invitees
    Invitee = Struct.new(:email, :keys)

    def initialize(keys, domains = EmailDomains.new)
      @keys = keys
      @domains = domains
    end

    # Whether someone's been invited to have it, and hasn't joined yet
    def waiting?(key)
      waiting.include?(key.id)
    end

    # nil if there's nobody, such as when we only know which colleague of yours made it, or
    # your site doesn't let people with that kind of address join
    def email_for(key)
      emails[key]
    end

    # One for each person, however many of the keys are theirs
    def to_a
      emails.group_by(&:last).map { |email, pairs| Invitee.new(email, pairs.map(&:first)) }
    end

    private

    def waiting
      @waiting ||= Key.waiting_for_owner.where(id: @keys.map(&:id)).pluck(:id).to_set
    end

    def emails
      @emails ||=
        begin
          emails = without_customer.index_with { |key| @domains.contact_for(key)&.downcase }.compact
          # Your team can choose any of these as the owner instead
          joined =
            User.not_staged.with_email(emails.values).pluck("lower(user_emails.email)").to_set
          emails.select { |_, email| joined.exclude?(email) && EmailValidator.allowed?(email) }
        end
    end

    def without_customer
      @keys.select do |key|
        key.active? && key.agreed != "ours" && @domains.needs_owner?(key) && !waiting?(key)
      end
    end
  end
end
