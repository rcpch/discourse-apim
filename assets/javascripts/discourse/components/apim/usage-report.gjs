import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import getURL from "discourse/lib/get-url";
import { resettableTracked } from "discourse/lib/tracked-tools";
import DNativeSelect from "discourse/ui-kit/d-native-select";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import {
  ago,
  describeChange,
  formatDate,
  formatNumber,
  t,
} from "../../lib/apim.js";
import ApimCustomer from "../modal/apim-customer.gjs";
import ApimFigure from "./figure.gjs";
import ApimMonthBars from "./month-bars.gjs";
import ApimOrganisationKeys from "./organisation-keys.gjs";
import ApimOrganisationList from "./organisation-list.gjs";
import ApimStaffHeader from "./staff-header.gjs";
import ApimUsageMonths from "./usage-months.gjs";

const AGREED = ["paying", "free", "unknown"];

const agreed = (organisation) => t(`agreed.${organisation.agreed}`);
const plans = ({ keys }) => [...new Set(keys.map(({ name }) => name))];
const change = ({ calls, previous_calls }) =>
  describeChange(calls, previous_calls, "usage_report");
const day = (date) => formatDate(date, { year: "numeric" });
const started = ({ started_on }) =>
  t("usage_report.started_on", { date: day(started_on) });
const stopped = ({ stopped_on }) =>
  t("no_calls_since", { date: day(stopped_on) });

// What every organisation used in a month or year
export default class ApimUsageReport extends Component {
  @service modal;

  @resettableTracked data = this.args.data;

  get updated() {
    const { synced_at } = this.data;
    return synced_at ? t("updated", { ago: ago(synced_at) }) : null;
  }

  get exportUrl() {
    return getURL(`/apim/usage.csv?period=${this.data.period.id}`);
  }

  get heading() {
    return t("usage_report.heading", { period: this.data.period.name });
  }

  get knownFrom() {
    const { known_from } = this.data;
    return known_from ? t("usage.known_from", { date: day(known_from) }) : null;
  }

  // The one that's shown, or that has the month that is
  get year() {
    const { period, years } = this.data;
    return years.find(({ id, months }) =>
      [id, ...months.map((month) => month.id)].includes(period.id)
    );
  }

  get months() {
    return [...this.year.months].reverse();
  }

  get month() {
    const { period } = this.data;
    return period.id === this.year.id ? null : period.id;
  }

  get figures() {
    const { totals } = this.data;

    return [
      {
        label: t("usage_report.calls"),
        value: totals.calls,
        note: change(totals),
      },
      {
        label: t("usage_report.organisations"),
        value: totals.organisations,
        note:
          totals.previous_organisations === null
            ? null
            : t("usage_report.year_before", {
                number: formatNumber(totals.previous_organisations),
              }),
      },
      {
        label: t("usage_report.started"),
        value: totals.started,
        note: t("usage_report.started_about"),
      },
      {
        label: t("usage_report.stopped"),
        value: totals.stopped,
        note: t("usage_report.stopped_about"),
      },
      {
        label: t("usage_report.above_guide"),
        value: totals.above_guide || null,
        note: t("usage_report.above_guide_about"),
      },
      {
        label: t("usage_report.own"),
        value: totals.own_calls || null,
        note: t("usage_report.own_about"),
      },
    ].filter(({ value }) => value !== null);
  }

  get filters() {
    return [
      ...AGREED.map((id) => ({
        id,
        label: t(`agreed.${id}`),
        matches: (organisation) => organisation.agreed === id,
      })),
      {
        id: "started",
        label: t("usage_report.started"),
        matches: ({ started_on }) => started_on,
      },
      {
        id: "stopped",
        label: t("usage_report.stopped"),
        matches: ({ stopped_on }) => stopped_on,
      },
      {
        id: "above_guide",
        label: t("usage_report.above_guide"),
        matches: ({ above_guide }) => above_guide,
      },
    ];
  }

  @action
  chooseYear(id) {
    // The first is what people see if they haven't chosen one
    this.args.onChoosePeriod(id === this.data.years[0].id ? null : id);
  }

  @action
  chooseMonth(id) {
    if (id) {
      this.args.onChoosePeriod(id);
    } else {
      this.chooseYear(this.year.id);
    }
  }

  @action
  async reload() {
    try {
      this.data = await ajax("/apim/usage.json", {
        data: { period: this.data.period.id },
      });
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  open(apiKey) {
    this.modal.show(ApimCustomer, {
      model: {
        apiKey,
        canManage: this.data.can_manage,
        usageKnown: this.data.ready,
        onUpdate: this.reload,
        onNote: this.reload,
      },
    });
  }

  <template>
    <div class="apim-page apim-dashboard apim-usage-report">
      <ApimStaffHeader
        @apiProblems={{this.data.api_problems}}
        @toContact={{this.data.to_contact}}
      >
        {{#if this.updated}}
          <span class="apim-note">{{this.updated}}</span>
        {{/if}}
        {{#if this.data.organisations}}
          <div class="apim-actions">
            <a
              class="btn btn-default btn-icon-text"
              data-auto-route="true"
              href={{this.exportUrl}}
            >
              {{dIcon "download"}}
              <span class="d-button-label">{{t "dashboard.export"}}</span>
            </a>
          </div>
        {{/if}}
      </ApimStaffHeader>

      {{#if this.data.ready}}
        <section class="apim-section">
          <div class="apim-usage-report__period">
            <h2 id="apim-usage-title" tabindex="-1">{{this.heading}}</h2>
            <div class="apim-usage-report__choices">
              <label class="apim-usage-report__choice">
                {{t "usage_report.year"}}
                <DNativeSelect
                  class="apim-select apim-usage-report__year"
                  @includeNone={{false}}
                  @onChange={{this.chooseYear}}
                  @value={{this.year.id}}
                  as |select|
                >
                  {{#each this.data.years key="id" as |year|}}
                    <select.Option
                      @value={{year.id}}
                    >{{year.name}}</select.Option>
                  {{/each}}
                </DNativeSelect>
              </label>
              <label class="apim-usage-report__choice">
                {{t "usage_report.month"}}
                <DNativeSelect
                  class="apim-select apim-usage-report__month"
                  @nonePlaceholder={{t "usage_report.all_months"}}
                  @onChange={{this.chooseMonth}}
                  @value={{this.month}}
                  as |select|
                >
                  {{#each this.months key="id" as |month|}}
                    <select.Option @value={{month.id}}>
                      {{month.name}}
                    </select.Option>
                  {{/each}}
                </DNativeSelect>
              </label>
            </div>
          </div>

          <p class="apim-note">
            {{t "usage_report.about"}}
            {{this.knownFrom}}
          </p>

          <dl class="apim-figures">
            {{#each this.figures as |figure|}}
              <ApimFigure
                @label={{figure.label}}
                @note={{figure.note}}
                @value={{formatNumber figure.value}}
              />
            {{/each}}
          </dl>
        </section>

        {{#if this.data.organisations}}
          {{#if this.data.monthly_totals}}
            <section class="apim-section">
              <h2>{{t "usage_report.by_month"}}</h2>
              <ApimUsageMonths @months={{this.data.monthly_totals}} />
            </section>
          {{/if}}

          <section class="apim-section">
            <h2>{{t "usage_report.by_organisation"}}</h2>
            <ApimOrganisationList
              @filters={{this.filters}}
              @organisations={{this.data.organisations}}
              as |organisations|
            >
              <table class="d-table apim-table">
                <thead class="d-table__header">
                  <tr class="d-table__row">
                    <th class="d-table__header-cell" scope="col">
                      {{t "organisations.name"}}
                    </th>
                    <th class="d-table__header-cell" scope="col">
                      {{t "agreed.label"}}
                    </th>
                    {{#unless this.month}}
                      <th class="d-table__header-cell" scope="col">
                        {{t "usage_report.by_month"}}
                      </th>
                    {{/unless}}
                    <th class="d-table__header-cell --number" scope="col">
                      {{t "usage_report.calls"}}
                    </th>
                    {{#if this.data.totals.above_guide}}
                      <th class="d-table__header-cell --number" scope="col">
                        {{t "usage_report.above_guide"}}
                      </th>
                    {{/if}}
                  </tr>
                </thead>
                <tbody class="d-table__body">
                  {{#each organisations key="id" as |organisation|}}
                    <tr class="d-table__row" data-key-id={{organisation.id}}>
                      <td class="d-table__cell --overview">
                        <ApimOrganisationKeys
                          @onOpen={{this.open}}
                          @organisation={{organisation}}
                        />
                        {{#if organisation.started_on}}
                          <p class="apim-note">{{started organisation}}</p>
                        {{/if}}
                        {{#if organisation.stopped_on}}
                          <p class="apim-note">{{stopped organisation}}</p>
                        {{/if}}
                      </td>
                      <td class="d-table__cell --detail">
                        <span class="d-table__mobile-label">
                          {{t "agreed.label"}}
                        </span>
                        <div>
                          {{agreed organisation}}
                          {{#each (plans organisation) as |plan|}}
                            <p class="apim-note">{{plan}}</p>
                          {{/each}}
                        </div>
                      </td>
                      {{#unless this.month}}
                        <td class="d-table__cell --detail">
                          <span class="d-table__mobile-label">
                            {{t "usage_report.by_month"}}
                          </span>
                          <div class="apim-usage-report__bars">
                            <ApimMonthBars
                              @calls={{organisation.months}}
                              @months={{this.data.months}}
                            />
                          </div>
                        </td>
                      {{/unless}}
                      <td class="d-table__cell --detail --number">
                        <span class="d-table__mobile-label">
                          {{t "usage_report.calls"}}
                        </span>
                        <div>
                          {{formatNumber organisation.calls}}
                          <p class="apim-note">{{change organisation}}</p>
                        </div>
                      </td>
                      {{#if organisation.above_guide}}
                        <td class="d-table__cell --detail --number">
                          <span class="d-table__mobile-label">
                            {{t "usage_report.above_guide"}}
                          </span>
                          {{formatNumber organisation.above_guide}}
                        </td>
                      {{else if this.data.totals.above_guide}}
                        <td class="d-table__cell --empty"></td>
                      {{/if}}
                    </tr>
                  {{/each}}
                </tbody>
              </table>
            </ApimOrganisationList>
          </section>
        {{else}}
          <p class="apim-note">{{t "usage_report.none"}}</p>
        {{/if}}
      {{else}}
        <p class="apim-note">{{t "follow_up.not_ready"}}</p>
      {{/if}}
    </div>
  </template>
}
