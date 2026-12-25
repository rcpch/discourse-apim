import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { ajax } from "discourse/lib/ajax";
import DFlashMessage from "discourse/ui-kit/d-flash-message";
import { ago, focusAfterRender, t } from "../../lib/apim.js";
import ApimAssistant from "./assistant.gjs";
import ApimKeyCard from "./key-card.gjs";
import ApimPlans from "./plans.gjs";
import ApimReportSettings from "./report-settings.gjs";

// A person's or group's keys
export default class ApimOwnerPage extends Component {
  @tracked newData = null;

  get data() {
    return this.newData ?? this.args.data;
  }

  get notReady() {
    return this.data.ready ? null : t("not_ready");
  }

  get outOfDate() {
    const { out_of_date, synced_at } = this.data;
    return out_of_date ? t("out_of_date", { ago: ago(synced_at) }) : null;
  }

  get updated() {
    const { out_of_date, synced_at, keys } = this.data;
    return synced_at && !out_of_date && keys.length
      ? t("updated", { ago: ago(synced_at) })
      : null;
  }

  // Someone with keys and nothing more to choose from doesn't need the list
  get showPlans() {
    const { owner, plans, keys, ready } = this.data;

    if (!ready) {
      return false;
    }

    return (
      plans.length > 0 || (!keys.length && (owner.is_self || owner.is_group))
    );
  }

  // Saves typing it again for another key
  get organisation() {
    return this.data.keys.find((key) => key.organisation)?.organisation;
  }

  // Takes them to their new key, as it might be a long way up from the plans
  @action
  showNewKey(data) {
    const existing = this.data.keys.map((key) => key.id);
    const added = data.keys.find((key) => !existing.includes(key.id));
    this.newData = data;

    if (added) {
      focusAfterRender(`#apim-key-${added.id}`);
    }
  }

  @action
  async reload() {
    this.newData = await ajax("/apim/keys.json", { data: this.args.query });
  }

  @action
  updateReports(reports) {
    this.newData = { ...this.data, reports };
  }

  <template>
    <div class="apim-page">
      <DFlashMessage role="status" @flash={{this.notReady}} @type="info" />
      <DFlashMessage role="status" @flash={{this.outOfDate}} @type="warning" />

      {{#each this.data.keys key="id" as |apiKey|}}
        <ApimKeyCard
          @apiKey={{apiKey}}
          @helpGroup={{this.data.help_group}}
          @onReload={{this.reload}}
          @owner={{this.data.owner}}
          @usageKnown={{this.data.synced_at}}
        />
      {{/each}}

      {{#if this.showPlans}}
        <ApimPlans
          @hasKeys={{this.data.keys.length}}
          @helpGroup={{this.data.help_group}}
          @onCreate={{this.showNewKey}}
          @organisation={{this.organisation}}
          @owner={{this.data.owner}}
          @plans={{this.data.plans}}
          @query={{@query}}
        />
      {{/if}}

      {{#if (and this.data.reports this.data.keys.length)}}
        <ApimReportSettings
          @onUpdate={{this.updateReports}}
          @owner={{this.data.owner}}
          @query={{@query}}
          @reports={{this.data.reports}}
        />
      {{/if}}

      {{#if (and this.data.assistant_address this.data.keys.length)}}
        <ApimAssistant
          @address={{this.data.assistant_address}}
          @topic="usage"
        />
      {{/if}}

      {{#if this.updated}}
        <p class="apim-note">{{this.updated}}</p>
      {{/if}}
    </div>
  </template>
}
