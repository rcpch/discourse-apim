import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { focusAfterRender, formatDate, t } from "../../lib/apim.js";

const choiceLabel = (choice) => t(`reports.${choice}`);
const removeLabel = (mailbox) =>
  t("reports.mailbox_remove", { email: mailbox.email });

export default class ApimReportSettings extends Component {
  @service siteSettings;

  @tracked saved = false;
  @tracked choice = null;
  @tracked exampleStatus = null;
  @tracked newMailbox = "";
  busy = false;

  // What they've just chosen, until it's saved
  get frequency() {
    return this.choice ?? this.args.reports.frequency;
  }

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

  async request(path, type, data = {}) {
    this.saved = false;

    try {
      return await ajax(`/apim/reports${path}.json`, {
        type,
        data: { ...this.args.query, ...data },
      });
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
    }

    return reports;
  }

  // The arrow keys pass through each choice, so they can be on to the next before the last
  // one is saved
  @action
  async choose(frequency) {
    const saving = this.choice !== null;
    this.choice = frequency;

    if (saving) {
      return;
    }

    let reports;

    do {
      frequency = this.choice;
      reports = await this.change("", "PUT", { frequency });
    } while (reports && this.choice !== frequency);

    this.choice = null;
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
    });
  }

  @action
  typeMailbox(event) {
    this.newMailbox = event.target.value;
  }

  @action
  addMailbox(event) {
    event.preventDefault();

    return this.once(async () => {
      if (await this.change("/mailboxes", "POST", { email: this.newMailbox })) {
        this.newMailbox = "";
      }
    });
  }

  @action
  removeMailbox(mailbox) {
    return this.once(async () => {
      if (await this.change(`/mailboxes/${mailbox.id}`, "DELETE")) {
        focusAfterRender("#apim-mailbox");
      }
    });
  }

  <template>
    <section class="apim-reports">
      <div class="apim-reports__header">
        <h3>{{t "reports.title"}}</h3>
        <span class="apim-reports__saved" role="status">
          {{#if this.saved}}{{dIcon "check"}} {{t "reports.saved"}}{{/if}}
        </span>
      </div>

      {{#if @reports.is_member}}
        <p class="apim-note">{{this.about}}</p>
        <fieldset>
          <legend>{{t "reports.question"}}</legend>
          {{#each @reports.choices as |choice|}}
            <label class="checkbox-label">
              <input
                checked={{eq choice this.frequency}}
                name="apim-report-frequency"
                type="radio"
                value={{choice}}
                {{on "change" (fn this.choose choice)}}
              />
              {{choiceLabel choice}}
            </label>
          {{/each}}
        </fieldset>
        {{#if this.alertsNote}}
          <p class="apim-note">{{this.alertsNote}}</p>
        {{/if}}

        {{#if this.sendsReports}}
          <div class="apim-reports__launch">
            <h4>{{t "reports.launch"}}</h4>
            <p>{{this.launchText}}</p>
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
            <span role="status">{{this.exampleStatus}}</span>
          </div>
        {{/if}}
      {{/if}}

      {{#if @owner.is_group}}
        <div class="apim-reports__mailboxes">
          <h4>{{t "reports.mailboxes"}}</h4>
          <p>{{t "reports.mailboxes_about"}}</p>
          {{#if @reports.mailboxes}}
            <ul>
              {{#each @reports.mailboxes as |mailbox|}}
                <li>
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
            <form {{on "submit" this.addMailbox}}>
              <label for="apim-mailbox">
                {{t "reports.mailbox_email"}}
              </label>
              <input
                id="apim-mailbox"
                required
                type="email"
                value={{this.newMailbox}}
                {{on "input" this.typeMailbox}}
              />
              <DButton
                class="btn-default"
                @label="discourse_apim.reports.mailbox_add"
                @type="submit"
              />
            </form>
          {{/if}}
        </div>
      {{/if}}
    </section>
  </template>
}
