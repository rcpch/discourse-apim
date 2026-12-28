# frozen_string_literal: true

module DiscourseApim
  # Tells whoever has a key what your team has done about it, and why. People get a message from
  # the site, with your team in it so that they can reply. Shared mailboxes can't be sent one of
  # those, so they get an email.
  class OwnerMessage
    # Does nothing if nobody has the key here
    def self.enqueue(about, key, notice: nil)
      return if !key.owner

      enqueue_for(
        key.owner,
        Jobs::DiscourseApim::MessageOwner,
        about:,
        key_id: key.id,
        notice_id: notice&.id,
      )
    end

    # Once for the message, and again for each shared mailbox that wants to know
    def self.enqueue_for(owner, job, **args)
      mailboxes = Recipient.for_owner(owner).mailboxes
      mailboxes = mailboxes.select { |mailbox| mailbox.entitled? && mailbox.wants_alerts? }

      Jobs.enqueue(job, **args)
      mailboxes.each { |mailbox| Jobs.enqueue(job, **args, mailbox_id: mailbox.id) }
    end
    private_class_method :enqueue_for

    def initialize(about, key, notice: nil, owner: key.owner)
      @about = about
      @key = key
      @notice = notice
      @owner = owner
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
      message = Mailer.owner_message(mailbox, @key, title:, paragraphs:)
      Email::Sender.new(message, :apim_owner_message).send
    end

    # For a customer who doesn't have the key here, so has a link to say whether they need it
    def email_customer(idle_check)
      message = Mailer.unused_key(idle_check, title:, paragraphs:, button: wording("button"))
      Email::Sender.new(message, :apim_unused_key).send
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
      wording("title")
    end

    def what_happened
      wording("text")
    end

    def what_to_do
      check = wording("check") if @notice&.replacement_due? && @notice.new_spare
      Joining.sentences(wording("action"), check)
    end

    # Opens their API keys page
    def button
      t("alert.button")
    end

    # In your team's own words
    def reason
      @notice&.reason
    end

    def raw
      [
        t("owner_message.greeting", name: DiscourseApim.owner_name(@owner)),
        what_happened,
        quoted_reason,
        what_to_do,
        "[#{button}](#{Discourse.base_url}#{DiscourseApim.owner_path(@owner)})",
        t("questions.#{@team ? "reply" : "contact"}"),
      ].compact.join("\n\n")
    end

    def paragraphs
      [*what_happened, *reason&.split(/\n+/), what_to_do]
    end

    # So that it's clear which words are your team's
    def quoted_reason
      reason&.lines&.map { |line| "> #{line}".strip }&.join("\n")
    end

    # People who've never been here might not know what their plan's called
    def facts
      {
        key: @owner ? @key.name : @key.name_with_apis,
        date: (TimeWindows.describe(@notice.due_on) if @notice&.due_on),
        count: 1,
      }
    end

    def wording(part)
      t("owner_message.#{@about}.#{part}", **facts)
    end

    def t(name, **facts)
      I18n.t("discourse_apim.#{name}", **facts)
    end
  end
end
