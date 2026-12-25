import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { focusAfterRender, formatDate, t } from "../../lib/apim.js";
import ApimReportFrequency from "./report-frequency.gjs";

const choiceLabel = (choice) => t(`reports.${choice}`);
const removeLabel = (mailbox) =>
  t("reports.mailbox_remove", { email: mailbox.email });

export default class ApimReportSettings extends Component {
  @service a11y;
  @service siteSettings;

  @tracked saved = false;
  @tracked exampleStatus = null;
  busy = false;
  form = null;
  newMailbox = { email: "" };

  get about() {
    const { owner, reports } = this.args;
    return t(owner.is_group ? "reports.about" : "reports.about_own", {
      email: reports.email,
    });
  }

  get sendsReports() {
    return this.siteSettings.discourse_apim_reports_enabled;
  }

  get alertsNote() {
    return (
      this.siteSettings.discourse_apim_alerts_enabled &&
      this.sendsReports &&
      t("reports.alerts_note")
    );
  }

  get launchText() {
    const { go_live_until } = this.args.reports;
    return go_live_until
      ? t("reports.launch_on", { date: formatDate(go_live_until) })
      : t("reports.launch_about");
  }

  get launchLabel() {
    return this.args.reports.go_live_until
      ? "discourse_apim.reports.launch_stop"
      : "discourse_apim.reports.launch_start";
  }

  // Returns nothing if it fails
  async request(path, type, data = {}) {
    this.saved = false;

    try {
      const reports = await ajax(`/apim/reports${path}.json`, {
        type,
        data: { ...this.args.query, ...data },
      });
      return reports ?? {};
    } catch (error) {
      popupAjaxError(error);
    }
  }

  // Ignores a second click before the first has finished. Disabling the button would do
  // that too, but anyone using a keyboard would lose their place.
  async once(work) {
    if (this.busy) {
      return;
    }

    this.busy = true;

    try {
      await work();
    } finally {
      this.busy = false;
    }
  }

  async change(path, type, data) {
    const reports = await this.request(path, type, data);

    if (reports) {
      this.args.onUpdate(reports);
      this.saved = true;
      this.a11y.announce(t("reports.saved"));
    }

    return reports;
  }

  @action
  choose(frequency) {
    return this.change("", "PUT", { frequency });
  }

  @action
  toggleLaunch() {
    return this.once(() =>
      this.change("", "PUT", { go_live: !this.args.reports.go_live_until })
    );
  }

  @action
  sendExample() {
    return this.once(async () => {
      this.exampleStatus = t("reports.example_sending");
      this.exampleStatus = (await this.request("/example", "POST"))
        ? t("reports.example_sent", { email: this.args.reports.email })
        : null;

      if (this.exampleStatus) {
        this.a11y.announce(this.exampleStatus);
      }
    });
  }

  @action
  registerForm(form) {
    this.form = form;
  }

  @action
  addMailbox({ email }) {
    return this.once(async () => {
      if (await this.change("/mailboxes", "POST", { email })) {
        await this.form.set("email", "");
        this.form.commit();
      }
    });
  }

  @action
  removeMailbox(mailbox) {
    return this.once(async () => {
      if (await this.change(`/mailboxes/${mailbox.id}`, "DELETE")) {
        focusAfterRender(".apim-reports__mailboxes input");
      }
    });
  }

  <template>
    <section class="apim-reports">
      <div class="apim-reports__header">
        <h3>{{t "reports.title"}}</h3>
        <span class="apim-saved">
          {{#if this.saved}}{{dIcon "check"}} {{t "reports.saved"}}{{/if}}
        </span>
      </div>

      {{#if @reports.is_member}}
        <p class="apim-note">{{this.about}}</p>
        <ApimReportFrequency
          @choices={{@reports.choices}}
          @frequency={{@reports.frequency}}
          @onChoose={{this.choose}}
          @question={{t "reports.question"}}
        />
        {{#if this.alertsNote}}
          <p class="apim-note">{{this.alertsNote}}</p>
        {{/if}}

        {{#if this.sendsReports}}
          <div class="apim-reports__launch">
            <h4 class="apim-reports__line">{{t "reports.launch"}}</h4>
            <p class="apim-reports__line">{{this.launchText}}</p>
            <DButton
              class="btn-default"
              @action={{this.toggleLaunch}}
              @label={{this.launchLabel}}
            />
            <DButton
              class="btn-flat"
              @action={{this.sendExample}}
              @label="discourse_apim.reports.example"
            />
            <span>{{this.exampleStatus}}</span>
          </div>
        {{/if}}
      {{/if}}

      {{#if @owner.is_group}}
        <div class="apim-reports__mailboxes">
          <h4 class="apim-reports__line">{{t "reports.mailboxes"}}</h4>
          <p class="apim-reports__line">{{t "reports.mailboxes_about"}}</p>
          {{#if @reports.mailboxes}}
            <ul class="apim-list apim-reports__line">
              {{#each @reports.mailboxes as |mailbox|}}
                <li class="apim-list__row apim-reports__address">
                  <span class="apim-reports__mailbox">
                    {{mailbox.email}}
                    <span class="apim-note">
                      {{#if mailbox.confirmed}}
                        {{choiceLabel mailbox.frequency}}
                      {{else}}
                        {{t "reports.mailbox_waiting"}}
                      {{/if}}
                    </span>
                  </span>
                  {{#if @owner.can_manage}}
                    <DButton
                      class="btn-flat btn-small"
                      @action={{fn this.removeMailbox mailbox}}
                      @icon="trash-can"
                      @translatedAriaLabel={{removeLabel mailbox}}
                      @translatedTitle={{removeLabel mailbox}}
                    />
                  {{/if}}
                </li>
              {{/each}}
            </ul>
          {{/if}}
          {{#if @owner.can_manage}}
            <Form
              @data={{this.newMailbox}}
              @onRegisterApi={{this.registerForm}}
              @onSubmit={{this.addMailbox}}
              as |form|
            >
              <form.Field
                @name="email"
                @title={{t "reports.mailbox_email"}}
                @type="input-email"
                @validation="required:trim"
                as |field|
              >
                <field.Control />
              </form.Field>
              <form.Actions>
                <form.Button
                  class="btn-default"
                  @label="discourse_apim.reports.mailbox_add"
                  @type="submit"
                />
              </form.Actions>
            </Form>
          {{/if}}
        </div>
      {{/if}}
    </section>
  </template>
}
