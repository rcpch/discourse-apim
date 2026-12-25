# frozen_string_literal: true

module DiscourseApim
  class Mailer < ActionMailer::Base
    include Email::BuildEmailHelper
    include ActiveSupport::NumberHelper

    MOST_IN_LIST = 10

    def report(recipient, report)
      I18n.with_locale(recipient.locale) do
        period = period_name(report)
        subject =
          if report.calls.zero?
            t("report.subject_idle", period: period)
          elsif report.attention.any?
            t(
              "report.subject_attention",
              period: period,
              calls: calls(report.calls),
              count: report.attention.size,
            )
          else
            t("report.subject", period: period, calls: calls(report.calls))
          end

        lines = report.lines.map { |line| present(line, report) }
        locals = {
          group: group_name(recipient),
          heading: t("report.heading", calls: calls(report.calls), period: period),
          comparison: comparison(report.calls, report.previous_calls, report),
          idle: report.calls.zero? && report.frequency != "daily" ? t("report.idle") : nil,
          watch:
            recipient.go_live_watch? ? t("report.watch", date: date(recipient.go_live_until)) : nil,
          lines: lines,
          ask: ask_purpose?(report) ? t("report.ask_purpose") : nil,
          url: url(recipient),
          button: t("report.button"),
        }

        deliver_to(recipient, subject, "report", locals, footer: "report")
      end
    end

    # Every customer, for your team
    def team_report(recipient, report)
      I18n.with_locale(recipient.locale) do
        period = period_name(report)
        contact = report.to_contact.size
        wording = contact > 0 ? "contact" : "quiet"
        subject =
          t(
            "team_report.subject.#{wording}",
            period: period,
            calls: calls(report.calls),
            count: contact,
          )

        locals = {
          heading: t("report.heading", calls: calls(report.calls), period: period),
          facts: [
            comparison(report.calls, report.previous_calls, report),
            t("team_report.keys", count: report.keys),
            rejected(report.rejected, report.calls),
          ].compact,
          sections: team_sections(report),
          url: "#{Discourse.base_url}/apim#{"/follow-up" if contact > 0}",
          button: t("team_report.button.#{wording}"),
        }

        deliver_to(recipient, subject, "team_report", locals, footer: "team_report")
      end
    end

    def alert(recipient, alert)
      I18n.with_locale(recipient.locale) do
        key = alert.key
        facts = alert_facts(alert)
        kind = alert.wording

        locals = {
          heading: t("alert.#{kind}.heading", **facts),
          paragraphs: [t("alert.#{kind}.text", **facts), t("alert.#{kind}.action", **facts)],
          about: about_key(recipient, key),
          url: url(recipient),
          button: t("alert.button"),
        }

        deliver_to(recipient, t("alert.#{kind}.subject", **facts), "alert", locals, footer: "alert")
      end
    end

    # Something your team has done about a key, for a shared mailbox
    def owner_message(recipient, key, title:, paragraphs:)
      I18n.with_locale(recipient.locale) do
        locals = {
          heading: title,
          paragraphs: [*paragraphs, t("questions.contact")],
          about: about_key(recipient, key),
          url: url(recipient),
          button: t("alert.button"),
        }

        deliver_to(recipient, title, "alert", locals, footer: "alert")
      end
    end

    # For somebody who doesn't have their key here. The link lets them answer without joining.
    def unused_key(idle_check, title:, paragraphs:, button:)
      reply_to = SiteSetting.contact_email.presence
      locals = {
        heading: title,
        paragraphs: [*paragraphs, (t("questions.email") if reply_to)].compact,
        about: nil,
        url: "#{Discourse.base_url}/apim/unused-keys/#{idle_check.token}",
        button:,
        footer: {
          text: t("unused.why_you", site: SiteSetting.title),
          options: [],
        },
      }

      write_to(idle_check.email, title, "alert", locals)
      # Otherwise it's an address that nobody reads
      headers("Reply-To" => reply_to) if reply_to
    end

    def confirm_mailbox(recipient)
      I18n.with_locale(recipient.locale) do
        facts = {
          group: group_name(recipient),
          site: SiteSetting.title,
          inviter: inviter(recipient),
        }

        locals = {
          heading: t("mailbox.heading", **facts),
          paragraphs: [t("mailbox.text", **facts), t("mailbox.ignore", **facts)],
          about: nil,
          url: preferences_url(recipient),
          button: t("mailbox.button"),
        }

        deliver_to(recipient, t("mailbox.subject"), "alert", locals)
      end
    end

    private

    def t(key, **args)
      I18n.t("discourse_apim.#{key}", **args)
    end

    # People can be in several groups, so say which one it's about
    def group_name(recipient)
      recipient.owner_group&.then { |group| DiscourseApim.owner_name(group) }
    end

    def about_key(recipient, key)
      Joining.list(group_name(recipient), key.name, key.azure_id)
    end

    def deliver_to(recipient, subject, template, locals, footer: nil)
      group = group_name(recipient)
      subject = Joining.bracketed(subject, group)
      locals = locals.merge(footer: footer && footer_links(recipient, footer))
      options = {}
      if footer
        options[:add_unsubscribe_link] = true
        options[:unsubscribe_url] = preferences_url(recipient)
      end

      write_to(recipient.address, subject, template, locals, **options)
    end

    def write_to(address, subject, template, locals, **options)
      build_email(
        address,
        {
          subject: "[#{SiteSetting.email_prefix.presence || SiteSetting.title}] #{subject}",
          body: render_part(template, :text, locals),
          # MessageBuilder fills in %{...} placeholders, so don't let ours look like one
          html_override: +render_part(template, :html, locals).gsub("%{", "%&#123;"),
          **options,
        },
      )
    end

    def render_part(template, format, locals)
      ActionController::Base.render(
        template: "discourse_apim/mailer/#{template}",
        formats: [format],
        layout: false,
        locals: locals,
      )
    end

    def footer_links(recipient, type)
      current = recipient.go_live_watch? ? "daily" : recipient.current_choice

      {
        text: t("footer.#{type}.#{current}"),
        change: t("footer.change"),
        options:
          (recipient.choices - [current]).map do |frequency|
            [t("frequency.#{frequency}"), preferences_url(recipient, frequency)]
          end,
      }
    end

    def preferences_url(recipient, frequency = nil)
      url = "#{Discourse.base_url}/apim/preferences/#{recipient.token}"
      frequency ? "#{url}?frequency=#{frequency}" : url
    end

    def url(recipient)
      Discourse.base_url + DiscourseApim.owner_path(recipient.owner)
    end

    def inviter(recipient)
      user = User.find_by(id: recipient.invited_by_id)
      user ? DiscourseApim.owner_name(user) : SiteSetting.title
    end

    def present(line, report)
      allowance = line.allowance
      comparison = comparison(line.calls, line.previous_calls, report)

      {
        name: line.key.name,
        reference: line.key.azure_id,
        calls: calls(line.calls),
        comparison:,
        figures: Joining.list(calls(line.calls), comparison),
        rejected: rejected(line.rejected, line.calls),
        status: t("status.#{line.status}"),
        attention: Health::NEEDS_ATTENTION.include?(line.status),
        percent: allowance && [(allowance.share * 100).floor, 100].min,
        bar_color: allowance && bar_color(allowance),
        allowance:
          allowance &&
            t(
              "report.#{limit_wording(allowance, report)}",
              used: number_to_delimited(allowance.used),
              limit: number_to_delimited(allowance.limit),
              date: date(allowance.ends_at.in_time_zone(TimeWindows.zone).to_date),
            ),
      }
    end

    # nil if there weren't any
    def rejected(count, total)
      return if count.zero?

      percent = (count * 100.0 / total).round
      t("report.rejected", calls: calls(count), percent: percent.zero? ? "<1" : percent)
    end

    def ask_purpose?(report)
      SiteSetting.discourse_apim_ask_purpose &&
        report.lines.any? { |line| line.calls > 0 && line.key.purpose.blank? }
    end

    def team_sections(report)
      unrecorded = report.unrecorded
      to_contact = report.to_contact.map { |key, why| [key.customer, why] }
      apis = report.apis.map { |api, total, problems| [api.name, about_api(total, problems)] }
      biggest =
        report.biggest.map do |key, count, previous|
          agreed = key.agreed && t("agreed.#{key.agreed}")
          about = Joining.list(calls(count), comparison(count, previous, report), agreed)
          [key.customer, about]
        end
      name_plans = ->(keys) { keys.map { |key| [key.customer, key.name] } }

      [
        team_section("to_contact", to_contact).tap do |section|
          section[:notes] << t("team_report.unrecorded", count: unrecorded) if unrecorded > 0
        end,
        team_section("apis", apis),
        team_section("biggest", biggest),
        team_section("started", name_plans.call(report.started)),
        team_section(
          "stopped",
          name_plans.call(report.stopped),
          period: t("report.previous.#{report.frequency}"),
        ),
      ].reject { |section| section[:items].empty? && section[:notes].empty? }
    end

    # Takes [[name, what to say about it]]
    def team_section(name, entries, **facts)
      more = entries.size - MOST_IN_LIST

      {
        title: t("team_report.#{name}", **facts),
        items: entries.first(MOST_IN_LIST).map { |entry, about| { name: entry, about: about } },
        notes: more > 0 ? [t("team_report.more", count: more)] : [],
      }
    end

    def about_api(total, problems)
      figures =
        Joining.list(
          calls(total.calls),
          (t("team_report.worked", percent: worked(total)) if total.failed),
          (t("team_report.average", seconds: seconds(total.average_ms)) if total.average_ms),
        )
      return figures if problems.empty?

      problems = Joining.sentences(*problems.map { |problem| about_problem(problem) })
      t("team_report.api_with_problems", figures:, problems:)
    end

    def about_problem(problem)
      wording =
        if problem.current?
          problem.kind
        else
          "#{problem.kind}_#{problem.from == problem.to ? "day" : "days"}"
        end

      t(
        "team_report.api_problem.#{wording}",
        from: date(problem.from),
        to: date(problem.to),
        percent: problem.failed_share && (problem.failed_share * 100).round,
        average: seconds(problem.average_ms),
        usual: seconds(problem.usual_ms),
      )
    end

    # Never 100 if any failed
    def worked(total)
      percent = (total.calls - total.failed) * 10_000 / total.calls / 100.0
      number_to_rounded(percent, precision: 2, strip_insignificant_zeros: true)
    end

    def seconds(milliseconds)
      return if !milliseconds
      number_to_rounded(
        [milliseconds / 1000.0, 0.01].max,
        precision: 2,
        strip_insignificant_zeros: true,
      )
    end

    def limit_wording(allowance, report)
      return "limit" if allowance.enforced
      report.frequency == "monthly" ? "guide_month" : "guide_so_far"
    end

    def bar_color(allowance)
      return "#b3261e" if allowance.blocking?
      allowance.near_limit? ? "#b26a00" : "#1f5fa8"
    end

    def calls(count)
      t("report.calls", count: count, number: number_to_delimited(count))
    end

    def comparison(calls, previous, report)
      return if !previous

      name = t("report.previous.#{report.frequency}")
      number = number_to_delimited(previous)
      return t("report.none_before", period: name) if previous.zero?

      change = ((calls - previous) * 100.0 / previous).round
      return t("report.same", period: name, number: number) if change.zero?

      t(
        change.positive? ? "report.up" : "report.down",
        percent: number_to_delimited(change.abs),
        period: name,
        number: number,
      )
    end

    def period_name(report)
      period = report.period

      case report.frequency
      when "daily"
        date(period.from)
      when "weekly"
        t("report.week", date: date(period.from))
      else
        I18n.l(period.from, format: "%B %Y")
      end
    end

    def date(date)
      I18n.l(date, format: "%-d %B")
    end

    def alert_facts(alert)
      details = alert.details
      zone = TimeWindows.zone
      time = ->(value) do
        I18n.l(Time.zone.parse(value).in_time_zone(zone), format: "%-d %B, %H:%M %Z") if value
      end

      {
        name: alert.key.name,
        used: number_to_delimited(details["used"]),
        limit: number_to_delimited(details["limit"]),
        percent: details["percent"],
        resets_at: time.call(details["ends_at"]),
        since: time.call(details["since"]),
        usual_calls: number_to_delimited(details["usual_calls"]),
        calls: number_to_delimited(details["calls"]),
        rejected: number_to_delimited(details["rejected"]),
        person: User.find_by(id: details["user_id"])&.username || t("alert.someone"),
        site: SiteSetting.title,
        api: details["api"],
      }
    end
  end
end
