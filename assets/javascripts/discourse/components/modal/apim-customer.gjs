import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { ajax } from "discourse/lib/ajax";
import { extractError, popupAjaxError } from "discourse/lib/ajax-error";
import getURL from "discourse/lib/get-url";
import EmailGroupUserChooser from "discourse/select-kit/components/email-group-user-chooser";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DModal from "discourse/ui-kit/d-modal";
import {
  describeLastCall,
  explainLeak,
  explainStatus,
  formatDate,
  t,
} from "../../lib/apim.js";
import ApimAllowance from "../apim/allowance.gjs";
import ApimStatus from "../apim/status.gjs";
import ApimUsage from "../apim/usage.gjs";

export default class ApimCustomer extends Component {
  @tracked savedKey = null;
  @tracked details = null;
  @tracked owner = this.ownerNames;
  @tracked guide = this.apiKey.guide_calls_per_month ?? "";
  @tracked saving = false;
  @tracked flash = null;
  @tracked flashType = null;

  constructor() {
    super(...arguments);
    this.load();
  }

  get apiKey() {
    return this.savedKey ?? this.args.model.apiKey;
  }

  get ownerNames() {
    return this.apiKey.owner ? [this.apiKey.owner.name] : [];
  }

  get reason() {
    return this.apiKey.needs_attention
      ? explainStatus("dashboard.reasons", this.apiKey)
      : null;
  }

  get leaked() {
    return explainLeak("dashboard.details", this.apiKey);
  }

  get created() {
    return formatDate(this.apiKey.created_at, { year: "numeric" });
  }

  get mailto() {
    return `mailto:${this.apiKey.azure_email}`;
  }

  get ownerUrl() {
    return getURL(this.apiKey.owner.path);
  }

  get messageUrl() {
    const { name, is_group } = this.apiKey.owner;
    const param = is_group ? "groupname" : "username";
    return getURL(`/new-message?${param}=${encodeURIComponent(name)}`);
  }

  get canSetGuide() {
    return !this.apiKey.allowance?.enforced;
  }

  get unchanged() {
    return (
      this.owner.join() === this.ownerNames.join() &&
      String(this.guide) === String(this.apiKey.guide_calls_per_month ?? "")
    );
  }

  async load() {
    try {
      this.details = await ajax(`/apim/keys/${this.apiKey.id}.json`, {
        data: { days: 30 },
      });
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  chooseOwner(names) {
    this.owner = names;
  }

  @action
  typeGuide(event) {
    this.guide = event.target.value;
  }

  @action
  async save() {
    this.saving = true;

    try {
      this.savedKey = await ajax(
        `/apim/dashboard/keys/${this.apiKey.id}.json`,
        {
          type: "PUT",
          data: {
            owner: this.owner[0] ?? "",
            ...(this.canSetGuide && { guide_calls_per_month: this.guide }),
          },
        }
      );
      this.args.model.onUpdate(this.apiKey);
      this.flash = t("dashboard.details.saved");
      this.flashType = "success";
      this.load();
    } catch (error) {
      this.flash = extractError(error);
      this.flashType = "error";
    } finally {
      this.saving = false;
    }
  }

  <template>
    <DModal
      class="apim-customer-modal"
      @closeModal={{@closeModal}}
      @flash={{this.flash}}
      @flashType={{this.flashType}}
      @title={{this.apiKey.customer}}
    >
      <:body>
        <div class="apim-page">
          <div>
            <ApimStatus @status={{this.apiKey.status}} />
            {{#if this.reason}}
              <p>{{this.reason}}</p>
            {{/if}}
            {{#if this.leaked}}
              <p>{{this.leaked}}</p>
            {{/if}}
          </div>

          <dl class="apim-details">
            <dt>{{t "dashboard.details.plan"}}</dt>
            <dd>{{this.apiKey.name}}</dd>
            {{#if (and this.apiKey.owner (not @model.canManage))}}
              <dt>{{t "dashboard.details.owner"}}</dt>
              <dd><a href={{this.ownerUrl}}>{{this.apiKey.owner.name}}</a></dd>
            {{/if}}
            {{#if this.apiKey.azure_email}}
              <dt>{{t "dashboard.details.contact"}}</dt>
              <dd>
                {{this.apiKey.azure_name}}
                <a href={{this.mailto}}>{{this.apiKey.azure_email}}</a>
              </dd>
            {{/if}}
            {{#if @model.usageKnown}}
              <dt>{{t "dashboard.details.last_call"}}</dt>
              <dd>{{describeLastCall this.apiKey}}</dd>
            {{/if}}
            <dt>{{t "dashboard.details.created"}}</dt>
            <dd>{{this.created}}</dd>
            <dt>{{t "dashboard.details.in_azure"}}</dt>
            <dd>
              {{this.apiKey.label}}
              <code>{{this.apiKey.reference}}</code>
            </dd>
          </dl>

          {{#if @model.canManage}}
            <form class="apim-customer-modal__manage">
              <div>
                <label for="apim-owner-filter">
                  {{t "dashboard.details.owner"}}
                </label>
                <EmailGroupUserChooser
                  @onChange={{this.chooseOwner}}
                  @options={{hash
                    maximum=1
                    includeGroups=true
                    excludeCurrentUser=false
                    filterPlaceholder="discourse_apim.dashboard.details.choose_owner"
                  }}
                  @value={{this.owner}}
                />
                {{#unless this.apiKey.owner}}
                  <p class="apim-note">
                    {{t "dashboard.details.no_owner"}}
                  </p>
                {{/unless}}
              </div>
              {{#if this.canSetGuide}}
                <div>
                  <label for="apim-guide">
                    {{t "dashboard.details.guide"}}
                  </label>
                  <input
                    aria-describedby="apim-guide-about"
                    id="apim-guide"
                    min="1"
                    type="number"
                    value={{this.guide}}
                    {{on "input" this.typeGuide}}
                  />
                  <p class="apim-note" id="apim-guide-about">
                    {{t "dashboard.details.guide_about"}}
                  </p>
                </div>
              {{/if}}
            </form>
          {{else if (not this.apiKey.owner)}}
            <p class="apim-note">{{t "dashboard.no_owner"}}</p>
          {{/if}}

          {{#if this.apiKey.allowance}}
            <ApimAllowance
              @allowance={{this.apiKey.allowance}}
              @forStaff={{true}}
              @knownFrom={{this.apiKey.known_from}}
            />
          {{/if}}

          {{#if @model.usageKnown}}
            <DConditionalLoadingSpinner @condition={{not this.details}}>
              <ApimUsage
                @days={{this.details.days}}
                @endpoints={{this.details.endpoints}}
                @inWindow={{true}}
                @problems={{this.details.problems}}
                @problemsKnownFrom={{this.details.problems_known_from}}
                @usageKey={{this.apiKey}}
              />
            </DConditionalLoadingSpinner>
          {{/if}}
        </div>
      </:body>
      <:footer>
        {{#if @model.canManage}}
          <DButton
            class="btn-primary"
            @action={{this.save}}
            @disabled={{this.unchanged}}
            @isLoading={{this.saving}}
            @label="discourse_apim.dashboard.details.save"
          />
        {{/if}}
        {{#if this.apiKey.owner}}
          <DButton
            class="btn-default"
            @href={{this.ownerUrl}}
            @label="discourse_apim.dashboard.details.page"
          />
        {{/if}}
        {{#if this.details.can_message}}
          <DButton
            class="btn-default"
            @href={{this.messageUrl}}
            @icon="envelope"
            @label="discourse_apim.dashboard.details.message"
          />
        {{/if}}
      </:footer>
    </DModal>
  </template>
}
