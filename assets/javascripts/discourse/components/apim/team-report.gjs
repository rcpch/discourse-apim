import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { t } from "../../lib/apim.js";
import ApimReportFrequency from "./report-frequency.gjs";

// How often someone on your team gets a summary of all your customers
export default class ApimTeamReport extends Component {
  @service a11y;

  @tracked changed = null;
  @tracked saved = false;
  @tracked exampleStatus = null;
  sending = false;

  get report() {
    return this.changed ?? this.args.report;
  }

  get about() {
    return t("team_report.about", { email: this.report.email });
  }

  @action
  async choose(frequency) {
    this.saved = false;

    try {
      const { report } = await ajax("/apim/dashboard/report.json", {
        type: "PUT",
        data: { frequency },
      });
      this.changed = report;
      this.saved = true;
      this.a11y.announce(t("reports.saved"));
    } catch (error) {
      popupAjaxError(error);
    }

    return this.saved;
  }

  // Disabling the button instead would make people using a keyboard lose their place
  @action
  async sendExample() {
    if (this.sending) {
      return;
    }

    this.sending = true;
    this.exampleStatus = t("reports.example_sending");

    try {
      await ajax("/apim/dashboard/report/example.json", { type: "POST" });
      this.exampleStatus = t("reports.example_sent", {
        email: this.report.email,
      });
      this.a11y.announce(this.exampleStatus);
    } catch (error) {
      this.exampleStatus = null;
      popupAjaxError(error);
    } finally {
      this.sending = false;
    }
  }

  <template>
    <section class="apim-reports">
      <div class="apim-reports__header">
        <h2>{{t "team_report.title"}}</h2>
        <span class="apim-saved">
          {{#if this.saved}}{{dIcon "check"}} {{t "reports.saved"}}{{/if}}
        </span>
      </div>
      <p class="apim-note">{{this.about}}</p>
      <ApimReportFrequency
        @choices={{this.report.choices}}
        @frequency={{this.report.frequency}}
        @onChoose={{this.choose}}
        @question={{t "team_report.question"}}
      />
      <div class="apim-actions">
        <DButton
          class="btn-default"
          @action={{this.sendExample}}
          @label="discourse_apim.reports.example"
        />
        <span>{{this.exampleStatus}}</span>
      </div>
    </section>
  </template>
}
