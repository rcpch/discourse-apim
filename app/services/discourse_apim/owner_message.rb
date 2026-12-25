# frozen_string_literal: true

module DiscourseApim
  # Tells whoever has a key what your team has done about it, and why. People get a message from
  # the site, with your team in it so that they can reply. Shared mailboxes can't be sent one of
  # those, so they get an email.
  class OwnerMessage
    # Does nothing if nobody has the key here
    def self.enqueue(about, key, notice: nil)
      return if !key.owner

      job = Jobs::DiscourseApimMessageOwner
      args = { about:, key_id: key.id, notice_id: notice&.id }
      mailboxes = Recipient.for_owner(key.owner).mailboxes
      mailboxes = mailboxes.select { |mailbox| mailbox.entitled? && mailbox.wants_alerts? }

      Jobs.enqueue(job, **args)
      mailboxes.each { |mailbox| Jobs.enqueue(job, **args, mailbox_id: mailbox.id) }
    end

    def initialize(about, key, notice: nil)
      @about = about
      @key = key
      @notice = notice
      @owner = key.owner
      @team = DiscourseApim.team
    end

    # Goes to groups that nobody can usually message, as Discourse's own SystemMessage does for
    # people. That can't write to a group.
    def deliver
      I18n.with_locale(group? ? SiteSetting.default_locale : @owner.effective_locale) do
        PostCreator.create!(
          Discourse.system_user,
          archetype: Archetype.private_message,
          subtype: TopicSubtype.system_message,
          target_usernames: (@owner.username if !group?),
          target_group_names: groups.map(&:name).join(","),
          title:,
          raw:,
          skip_validations: true,
        )
      end
    end

    def email(mailbox)
      paragraphs = [what_happened, *@notice&.reason&.split(/\n+/), what_to_do]
      message = Mailer.owner_message(mailbox, @key, title:, paragraphs:)
      Email::Sender.new(message, :apim_owner_message).send
    end

    private

    def group?
      @owner.is_a?(Group)
    end

    # It could be your team's own key
    def groups
      [(@owner if group?), @team].compact.uniq
    end

    def title
      t("owner_message.#{@about}.title", date:)
    end

    def what_happened
      t("owner_message.#{@about}.text", key: @key.name, date:)
    end

    def what_to_do
      t("owner_message.#{@about}.action")
    end

    def raw
      [
        t("owner_message.greeting", name: DiscourseApim.owner_name(@owner)),
        what_happened,
        quoted_reason,
        what_to_do,
        "[#{t("alert.button")}](#{Discourse.base_url}#{DiscourseApim.owner_path(@owner)})",
        t("questions.#{@team ? "reply" : "contact"}"),
      ].compact.join("\n\n")
    end

    # So that it's clear which words are your team's
    def quoted_reason
      @notice&.reason&.lines&.map { |line| "> #{line}".strip }&.join("\n")
    end

    def date
      @notice&.due_on&.then { |due_on| TimeWindows.describe(due_on) }
    end

    def t(name, **facts)
      I18n.t("discourse_apim.#{name}", **facts)
    end
  end
end
