import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { next } from "@ember/runloop";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import DFlashMessage from "discourse/ui-kit/d-flash-message";
import {
  ago,
  describeChange,
  formatNumber,
  percentOf,
  t,
} from "../../lib/apim.js";
import ApimAskIfNeeded from "../modal/apim-ask-if-needed.gjs";
import ApimAskToReplace from "../modal/apim-ask-to-replace.gjs";
import ApimBulkInvite from "../modal/apim-bulk-invite.gjs";
import ApimContactCustomers from "../modal/apim-contact-customers.gjs";
import ApimCustomer from "../modal/apim-customer.gjs";
import ApimPlan from "../modal/apim-plan.gjs";
import ApimReplaceUnused from "../modal/apim-replace-unused.gjs";
import ApimRetireKeys from "../modal/apim-retire-keys.gjs";
import ApimAssistant from "./assistant.gjs";
import ApimAttentionList from "./attention-list.gjs";
import ApimCustomerTable from "./customer-table.gjs";
import ApimFigure from "./figure.gjs";
import ApimPlanTable from "./plan-table.gjs";
import ApimProblems from "./problems.gjs";
import ApimStaffHeader from "./staff-header.gjs";
import ApimTeamReport from "./team-report.gjs";
import ApimUsageChart from "./usage-chart.gjs";

const CHANNEL = "/apim/dashboard";

export default class ApimDashboard extends Component {
  @service a11y;
  @service messageBus;
  @service modal;
  @service siteSettings;

  @tracked newData = null;
  @tracked refreshing = false;

  settingsUrl = getURL("/admin/plugins/discourse-apim/settings");

  constructor() {
    super(...arguments);
    this.messageBus.subscribe(
      CHANNEL,
      this.reload,
      this.args.data.message_bus_last_id
    );
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.messageBus.unsubscribe(CHANNEL, this.reload);
  }

  get data() {
    return this.newData ?? this.args.data;
  }

  get updated() {
    const { synced_at } = this.data;
    return synced_at ? t("updated", { ago: ago(synced_at) }) : null;
  }

  get error() {
    const { error } = this.data;
    return error ? t("dashboard.error", { error }) : null;
  }

  // For admins, as they can fix it
  get reportsNote() {
    const { error, logs_problem: problem } = this.data;
    return problem && !error ? t("dashboard.using_reports", { problem }) : null;
  }

  get widespreadNote() {
    const { widespread } = this.data;
    return widespread ? t(`dashboard.widespread.${widespread}`) : null;
  }

  // They start off, so make sure that's not overlooked
  get emailsNote() {
    const {
      discourse_apim_reports_enabled: reports,
      discourse_apim_alerts_enabled: alerts,
    } = this.siteSettings;

    if (!this.data.can_change_settings || (reports && alerts)) {
      return null;
    }

    return t(
      `dashboard.${reports ? "alerts_off" : alerts ? "reports_off" : "both_off"}`
    );
  }

  get dayCalls() {
    const { day_calls } = this.data.totals;
    return day_calls === null ? null : formatNumber(day_calls);
  }

  get change() {
    const { calls, previous_calls } = this.data.totals;
    return describeChange(calls, previous_calls);
  }

  get rejectedNote() {
    const { rejected, calls } = this.data.totals;
    return t("dashboard.rejected_share", {
      percent: percentOf(rejected, calls),
    });
  }

  get average() {
    const { average_ms } = this.data.totals;
    return (
      average_ms &&
      t("usage.milliseconds", { number: formatNumber(average_ms) })
    );
  }

  get keyCount() {
    return t("dashboard.of_all", { count: this.data.totals.keys });
  }

  // Starts an update. We hear when it's finished.
  @action
  async refresh() {
    this.refreshing = true;

    try {
      await ajax("/apim/dashboard/refresh.json", { type: "POST" });
    } catch (error) {
      this.refreshing = false;
      popupAjaxError(error);
    }
  }

  @action
  async reload() {
    try {
      const { error, widespreadNote } = this;
      this.newData = await ajax("/apim/dashboard.json");

      if (this.error && this.error !== error) {
        this.a11y.announce(this.error, "assertive");
      }

      if (this.widespreadNote && this.widespreadNote !== widespreadNote) {
        this.a11y.announce(this.widespreadNote);
      }
    } catch {
      // There'll be another update in a few minutes
    } finally {
      this.refreshing = false;
    }
  }

  @action
  openLinked() {
    const { linkedKey } = this.args;
    const linked = this.data.keys.find(({ id }) => String(id) === linkedKey);

    if (!linked) {
      return;
    }

    // Discourse closes any dialogs when it's finished changing page
    next(async () => {
      await this.openCustomer(linked);

      // Unless they've followed another link
      if (this.args.linkedKey === linkedKey) {
        this.args.onCloseLinked();
      }
    });
  }

  @action
  openCustomer(apiKey) {
    return this.modal.show(ApimCustomer, {
      model: {
        apiKey,
        canManage: this.data.can_manage,
        usageKnown: Boolean(this.data.synced_at),
        onUpdate: this.updateKey,
        onNote: this.reload,
      },
    });
  }

  @action
  inviteCustomers(keys) {
    this.modal.show(ApimBulkInvite, {
      model: {
        keys,
        message: this.data.bulk_invitation.message,
        usageKnown: Boolean(this.data.synced_at),
        onUpdate: this.updateKeys,
      },
    });
  }

  @action
  contactCustomers(keys) {
    this.modal.show(ApimContactCustomers, { model: { keys } });
  }

  @action
  askIfNeeded(keys) {
    this.modal.show(ApimAskIfNeeded, {
      model: { keys, onUpdate: this.updateKeys },
    });
  }

  @action
  askToReplace(keys) {
    this.modal.show(ApimAskToReplace, {
      model: {
        keys,
        usageKnown: Boolean(this.data.synced_at),
        onUpdate: this.updateKeys,
      },
    });
  }

  @action
  replaceUnused(keys) {
    this.modal.show(ApimReplaceUnused, { model: { keys } });
  }

  @action
  retireKeys(keys) {
    this.modal.show(ApimRetireKeys, { model: { keys } });
  }

  @action
  openPlan(plan) {
    this.modal.show(ApimPlan, { model: { plan, onUpdate: this.update } });
  }

  @action
  update(data) {
    this.newData = data;
  }

  @action
  updateKey(changed) {
    this.updateKeys([changed]);
  }

  @action
  updateKeys(changed) {
    const changes = new Map(changed.map((key) => [key.id, key]));
    this.newData = {
      ...this.data,
      keys: this.data.keys.map((key) => changes.get(key.id) ?? key),
    };
  }

  <template>
    <div
      class="apim-page apim-dashboard"
      {{didInsert this.openLinked}}
      {{didUpdate this.openLinked @linkedKey}}
    >
      <ApimStaffHeader
        @apiProblems={{this.data.api_problems}}
        @toContact={{this.data.to_contact}}
      >
        {{#if this.data.ready}}
          {{#if this.updated}}
            <span class="apim-note">{{this.updated}}</span>
          {{/if}}
          <div class="apim-actions">
            <DButton
              class="btn-default"
              @action={{this.refresh}}
              @icon="rotate"
              @isLoading={{this.refreshing}}
              @label="discourse_apim.dashboard.refresh"
            />
            {{#if this.data.can_change_settings}}
              <DButton
                class="btn-default"
                @href={{this.settingsUrl}}
                @icon="gear"
                @label="discourse_apim.dashboard.settings"
              />
            {{/if}}
          </div>
        {{/if}}
      </ApimStaffHeader>

      <DFlashMessage @flash={{this.error}} @type="error" />
      <DFlashMessage @flash={{this.widespreadNote}} @type="warning" />
      {{#if this.reportsNote}}
        <p class="apim-note">{{this.reportsNote}}</p>
      {{/if}}
      {{#if this.emailsNote}}
        <p class="apim-note">{{this.emailsNote}}</p>
      {{/if}}

      {{#if this.data.ready}}
        {{#if this.data.synced_at}}
          <ApimAttentionList
            @keys={{this.data.keys}}
            @onOpen={{this.openCustomer}}
          />

          <section class="apim-section">
            <h2>{{t "usage.title"}}</h2>
            <dl class="apim-figures">
              {{#if this.dayCalls}}
                <ApimFigure
                  @label={{t "dashboard.day_calls"}}
                  @value={{this.dayCalls}}
                />
              {{/if}}
              <ApimFigure
                @label={{t "dashboard.month_calls"}}
                @note={{this.change}}
                @value={{formatNumber this.data.totals.calls}}
              />
              <ApimFigure
                @label={{t "usage.rejected"}}
                @note={{this.rejectedNote}}
                @value={{formatNumber this.data.totals.rejected}}
              />
              <ApimFigure
                @label={{t "dashboard.in_use"}}
                @note={{this.keyCount}}
                @value={{formatNumber this.data.totals.active_keys}}
              />
              {{#if this.average}}
                <ApimFigure
                  @label={{t "usage.average"}}
                  @value={{this.average}}
                />
              {{/if}}
            </dl>
            {{#if this.data.totals.calls}}
              <ApimUsageChart
                @days={{this.data.days}}
                @knownFrom={{this.data.known_from}}
              />
            {{/if}}
          </section>
        {{/if}}

        <ApimCustomerTable
          @apis={{this.data.apis}}
          @keys={{this.data.keys}}
          @onAskIfNeeded={{this.askIfNeeded}}
          @onAskToReplace={{this.askToReplace}}
          @onContact={{this.contactCustomers}}
          @onInvite={{if this.data.bulk_invitation this.inviteCustomers}}
          @onOpen={{this.openCustomer}}
          @onReplaceUnused={{this.replaceUnused}}
          @onRetire={{if this.data.can_manage this.retireKeys}}
          @plans={{this.data.plans}}
          @usageKnown={{this.data.synced_at}}
        />

        {{#if this.data.problems}}
          <section class="apim-section">
            <h2>{{t "problems.title_all"}}</h2>
            <ApimProblems
              @forStaff={{true}}
              @id="apim-problems"
              @problems={{this.data.problems}}
            />
          </section>
        {{/if}}

        <ApimPlanTable
          @canManage={{this.data.can_manage}}
          @onEdit={{this.openPlan}}
          @plans={{this.data.plans}}
          @usageKnown={{this.data.synced_at}}
        />

        {{#if this.data.report}}
          <ApimTeamReport @report={{this.data.report}} />
        {{/if}}

        {{#if this.data.assistant_address}}
          <ApimAssistant
            @address={{this.data.assistant_address}}
            @topic="customers"
          >
            <p>{{t "assistant.customers.care"}}</p>
          </ApimAssistant>
        {{/if}}
      {{else}}
        <DEmptyState
          @body={{t "dashboard.first_about"}}
          @ctaAction={{this.refresh}}
          @ctaDisabled={{this.refreshing}}
          @ctaLabel={{t "dashboard.first_button"}}
          @identifier="apim"
          @tipText={{if this.refreshing (t "dashboard.first_wait")}}
          @title={{t "dashboard.first_title"}}
        />
      {{/if}}
    </div>
  </template>
}
