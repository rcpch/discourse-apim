import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { fn } from "@ember/helper";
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
  agreedWith,
  describeLastCall,
  describeUnset,
  explainLeak,
  explainStatus,
  focusAfterRender,
  formatDate,
  mailtoLink,
  t,
} from "../../lib/apim.js";
import ApimAgreedSelect from "../apim/agreed-select.gjs";
import ApimAllowance from "../apim/allowance.gjs";
import ApimNotes from "../apim/notes.gjs";
import ApimStatus from "../apim/status.gjs";
import ApimUsage from "../apim/usage.gjs";

export default class ApimCustomer extends Component {
  @tracked savedKey = null;
  @tracked details = null;
  @tracked form = this.current;
  @tracked saving = false;
  @tracked flash = null;
  @tracked flashType = null;

  // Where this was opened from
  page = document.querySelector("#main-outlet .apim-page");
  place = this.names.indexOf(
    document.activeElement.closest("li, tr")?.querySelector(".apim-link")
  );

  constructor() {
    super(...arguments);
    this.load();
  }

  // What they've changed might have taken the customer off a list, so carry on from whoever's
  // there now
  willDestroy() {
    super.willDestroy(...arguments);
    focusAfterRender(
      () => this.names[Math.min(this.place, this.names.length - 1)],
      { onlyIfLost: true }
    );
  }

  get names() {
    return [...this.page.querySelectorAll(".apim-link")];
  }

  get apiKey() {
    return this.savedKey ?? this.args.model.apiKey;
  }

  // What the form can change, by the names the server has for them
  get current() {
    const { owner, guide_calls_per_month } = this.apiKey;

    return {
      owner: owner?.name ?? "",
      arrangement: this.apiKey.arrangement ?? "",
      guide_calls_per_month: String(guide_calls_per_month ?? ""),
      contact: this.apiKey.contact ?? "",
      organisation: this.apiKey.organisation ?? "",
      purpose: this.apiKey.purpose ?? "",
    };
  }

  // Leaves out anything they haven't touched, as somebody else might be changing that
  get changes() {
    return Object.entries(this.form).filter(
      ([name, value]) => value !== this.current[name]
    );
  }

  get unchanged() {
    return !this.changes.length;
  }

  get ownerNames() {
    return this.form.owner ? [this.form.owner] : [];
  }

  get agreed() {
    return t(`agreed.${agreedWith(this.apiKey)}`);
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

  async load() {
    try {
      this.details = await ajax(`/apim/keys/${this.apiKey.id}.json`, {
        data: { days: 30 },
      });
    } catch (error) {
      popupAjaxError(error);
    }
  }

  change(name, value) {
    this.form = { ...this.form, [name]: value };
  }

  @action
  chooseOwner(names) {
    this.change("owner", names[0] ?? "");
  }

  @action
  chooseArrangement(arrangement) {
    this.change("arrangement", arrangement ?? "");
  }

  @action
  type(name, event) {
    this.change(name, event.target.value);
  }

  @action
  async save() {
    this.saving = true;

    try {
      this.savedKey = await ajax(
        `/apim/dashboard/keys/${this.apiKey.id}.json`,
        {
          type: "PUT",
          data: Object.fromEntries(this.changes),
        }
      );
      this.form = this.current;
      await this.args.model.onUpdate(this.apiKey);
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
            {{#unless @model.canManage}}
              <dt>{{t "agreed.label"}}</dt>
              <dd>{{this.agreed}}</dd>
              {{#if this.apiKey.owner}}
                <dt>{{t "dashboard.details.owner"}}</dt>
                <dd><a
                    href={{this.ownerUrl}}
                  >{{this.apiKey.owner.name}}</a></dd>
              {{/if}}
              {{#if this.apiKey.organisation}}
                <dt>{{t "dashboard.details.organisation"}}</dt>
                <dd>{{this.apiKey.organisation}}</dd>
              {{/if}}
              {{#if this.apiKey.purpose}}
                <dt>{{t "dashboard.details.purpose"}}</dt>
                <dd class="apim-about__purpose">{{this.apiKey.purpose}}</dd>
              {{/if}}
              {{#if this.apiKey.contact}}
                <dt>{{t "dashboard.details.write_to"}}</dt>
                <dd><a
                    href={{mailtoLink this.apiKey.contact}}
                  >{{this.apiKey.contact}}</a></dd>
              {{/if}}
            {{/unless}}
            {{#if this.apiKey.azure_email}}
              <dt>{{t "dashboard.details.contact"}}</dt>
              <dd>
                {{this.apiKey.azure_name}}
                <a
                  href={{mailtoLink this.apiKey.azure_email}}
                >{{this.apiKey.azure_email}}</a>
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
            <form class="apim-form apim-customer-modal__manage">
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
                  @value={{this.ownerNames}}
                />
                {{#unless this.apiKey.owner}}
                  <p class="apim-note">
                    {{t "dashboard.details.no_owner"}}
                  </p>
                {{/unless}}
              </div>
              <div>
                <label for="apim-agreed">{{t "agreed.label"}}</label>
                <ApimAgreedSelect
                  aria-describedby="apim-agreed-about"
                  id="apim-agreed"
                  @onChange={{this.chooseArrangement}}
                  @unset={{describeUnset this.apiKey.plan_agreed}}
                  @value={{this.form.arrangement}}
                />
                <p class="apim-note" id="apim-agreed-about">
                  {{t "agreed.about"}}
                </p>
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
                    value={{this.form.guide_calls_per_month}}
                    {{on "input" (fn this.type "guide_calls_per_month")}}
                  />
                  <p class="apim-note" id="apim-guide-about">
                    {{t "dashboard.details.guide_about"}}
                  </p>
                </div>
              {{/if}}
              <div>
                <label for="apim-contact">
                  {{t "dashboard.details.write_to"}}
                </label>
                <input
                  aria-describedby="apim-contact-about"
                  id="apim-contact"
                  type="email"
                  value={{this.form.contact}}
                  {{on "input" (fn this.type "contact")}}
                />
                <p class="apim-note" id="apim-contact-about">
                  {{t "dashboard.details.write_to_about"}}
                </p>
              </div>
              <div>
                <label for="apim-organisation">
                  {{t "dashboard.details.organisation"}}
                </label>
                <input
                  id="apim-organisation"
                  maxlength="200"
                  type="text"
                  value={{this.form.organisation}}
                  {{on "input" (fn this.type "organisation")}}
                />
              </div>
              <div class="apim-customer-modal__purpose">
                <label for="apim-purpose">
                  {{t "dashboard.details.purpose"}}
                </label>
                <textarea
                  id="apim-purpose"
                  maxlength="2000"
                  rows="3"
                  value={{this.form.purpose}}
                  {{on "input" (fn this.type "purpose")}}
                ></textarea>
              </div>
            </form>
          {{else if (not this.apiKey.owner)}}
            <p class="apim-note">{{t "dashboard.no_owner"}}</p>
          {{/if}}

          <DConditionalLoadingSpinner @condition={{not this.details}}>
            <ApimNotes
              @keyId={{this.apiKey.id}}
              @notes={{this.details.notes}}
              @onChange={{@model.onNote}}
            />

            {{#if this.apiKey.allowance}}
              <ApimAllowance
                @allowance={{this.apiKey.allowance}}
                @forStaff={{true}}
                @knownFrom={{this.apiKey.known_from}}
              />
            {{/if}}

            {{#if @model.usageKnown}}
              <ApimUsage
                @days={{this.details.days}}
                @endpoints={{this.details.endpoints}}
                @inWindow={{true}}
                @problems={{this.details.problems}}
                @problemsKnownFrom={{this.details.problems_known_from}}
                @usageKey={{this.apiKey}}
              />
            {{/if}}
          </DConditionalLoadingSpinner>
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
