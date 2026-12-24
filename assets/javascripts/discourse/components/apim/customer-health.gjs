import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import DFilterInput from "discourse/ui-kit/d-filter-input";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import {
  ago,
  agreedWith,
  describeChange,
  formatDate,
  formatMonth,
  formatNumber,
  mailtoLink,
  t,
  wrapAddress,
} from "../../lib/apim.js";
import ApimCustomer from "../modal/apim-customer.gjs";
import ApimFigure from "./figure.gjs";
import ApimFilters from "./filters.gjs";
import ApimMeter from "./meter.gjs";
import ApimMonthBars from "./month-bars.gjs";
import ApimNote from "./note.gjs";
import ApimStaffHeader from "./staff-header.gjs";

const AGREED = ["paying", "free", "unknown"];

const FILTERS = {
  all: () => true,
  to_do: ({ steps }) => steps.length,
  ...Object.fromEntries(
    AGREED.map((agreed) => [
      agreed,
      (organisation) => agreedWith(organisation) === agreed,
    ])
  ),
};

const filterLabel = (id) =>
  AGREED.includes(id) ? t(`agreed.${id}`) : t(`health.filters.${id}`);
const agreed = (organisation) => t(`agreed.${agreedWith(organisation)}`);
const plans = ({ keys }) => [...new Set(keys.map(({ name }) => name))];
const several = ({ keys }) => keys.length > 1;
// Some are only known by their address, so there's no need to say it twice
const contactShown = (organisation) =>
  (several(organisation)
    ? organisation.keys.map(({ title }) => title)
    : [organisation.name]
  ).includes(organisation.contact);
const groupOwner = ({ keys }) =>
  keys.map(({ owner }) => owner).find((owner) => owner?.is_group);
const groupUrl = ({ name }) => getURL(`/g/${encodeURIComponent(name)}`);
const calls = (organisation) =>
  t("dashboard.calls", { calls: formatNumber(organisation.calls) });
const change = (organisation) =>
  describeChange(organisation.calls, organisation.previous_calls, "dashboard");
const limit = ({ limit: { used, limit: most, enforced } }) =>
  t(enforced ? "dashboard.limit_blocks" : "dashboard.limit_guide", {
    percent: formatNumber(Math.floor((used * 100) / most)),
    limit: formatNumber(most),
  });
const hidden = ({ hidden_until }) =>
  t("notes.hidden", { date: formatDate(hidden_until, { year: "numeric" }) });

function figure(label, organisations) {
  const count = organisations.length;

  return {
    label,
    calls: formatNumber(
      organisations.reduce((sum, organisation) => sum + organisation.calls, 0)
    ),
    organisations: t("health.organisations", {
      count,
      number: formatNumber(count),
    }),
  };
}

// A report on every customer, with a line for each. People print it, so it's all on one page.
export default class ApimCustomerHealth extends Component {
  @service modal;
  @service siteSettings;

  @tracked newData = null;
  @tracked filter = "all";
  @tracked search = "";

  exportUrl = getURL("/apim/health-report/organisations.csv");

  get data() {
    return this.newData ?? this.args.data;
  }

  get updated() {
    const { synced_at } = this.data;
    return synced_at ? t("updated", { ago: ago(synced_at) }) : null;
  }

  get printed() {
    return t("health.printed", {
      site: this.siteSettings.title,
      date: formatDate(this.data.synced_at, { year: "numeric" }),
    });
  }

  get knownFrom() {
    const { known_from } = this.data;
    return known_from
      ? t("usage.known_from", {
          date: formatDate(known_from, { year: "numeric" }),
        })
      : null;
  }

  get unused() {
    const { unused: count } = this.data;
    return count
      ? t("health.unused", { count, number: formatNumber(count) })
      : null;
  }

  get somethingMissing() {
    const { can_manage, organisations } = this.data;
    return (
      can_manage &&
      organisations.some(
        (organisation) =>
          !organisation.purposes.length || FILTERS.unknown(organisation)
      )
    );
  }

  get figures() {
    const { organisations } = this.data;

    return [
      figure(t("health.total"), organisations),
      ...AGREED.map((id) =>
        figure(filterLabel(id), organisations.filter(FILTERS[id]))
      ),
    ];
  }

  // Azure's figures might not go back far enough
  get compared() {
    return this.data.organisations.some(
      ({ previous_calls }) => previous_calls !== null
    );
  }

  get limitsSince() {
    return t("health.since", { month: formatMonth(this.data.limits_from) });
  }

  // Everything except the filter, so its counts match what choosing it shows
  get searched() {
    const terms = this.search.trim().toLowerCase();

    return this.data.organisations.filter(
      ({ name, contact, purposes, keys }) =>
        !terms ||
        [
          name,
          contact,
          ...purposes,
          ...keys.flatMap((key) => [key.customer, key.azure_email, key.name]),
        ].some((value) => value?.toLowerCase().includes(terms))
    );
  }

  get filters() {
    return Object.entries(FILTERS)
      .map(([id, matches]) => ({
        id,
        count: this.searched.filter(matches).length,
        used: this.data.organisations.some(matches),
      }))
      .filter(({ id, used }) => used || id === this.filter)
      .map(({ id, count }) => ({
        id,
        selected: id === this.filter,
        label: `${filterLabel(id)} (${formatNumber(count)})`,
      }));
  }

  get organisations() {
    return this.searched.filter(FILTERS[this.filter]);
  }

  get showing() {
    const [count, total] = [
      this.organisations.length,
      this.data.organisations.length,
    ];
    return count < total
      ? t("health.showing", {
          count: total,
          shown: formatNumber(count),
          number: formatNumber(total),
        })
      : null;
  }

  @action
  chooseFilter(filter) {
    this.filter = filter;
  }

  @action
  type(event) {
    this.search = event.target.value;
  }

  @action
  print() {
    window.print();
  }

  @action
  async reload() {
    try {
      this.newData = await ajax("/apim/health-report.json");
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
    <div class="apim-page apim-dashboard apim-health">
      <ApimStaffHeader @toContact={{this.data.to_contact}}>
        {{#if this.updated}}
          <span class="apim-note">{{this.updated}}</span>
        {{/if}}
        {{#if this.data.organisations}}
          <div class="apim-actions">
            <DButton
              class="btn-default"
              @action={{this.print}}
              @icon="print"
              @label="discourse_apim.health.print"
            />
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

      <section>
        <div>
          <h2>{{t "health.title"}}</h2>
          {{#if this.data.organisations}}
            <p class="apim-health__printed">{{this.printed}}</p>
            <p class="apim-note">
              {{t "health.about"}}
              {{this.unused}}
              {{this.knownFrom}}
            </p>
            {{#if this.somethingMissing}}
              <p class="apim-note apim-health__missing">
                {{t "health.missing"}}
              </p>
            {{/if}}
          {{else}}
            <p class="apim-note">
              {{t (if this.data.ready "health.none" "follow_up.not_ready")}}
            </p>
          {{/if}}
        </div>

        {{#if this.data.organisations}}
          <dl class="apim-figures">
            {{#each this.figures as |total|}}
              <ApimFigure
                @label={{total.label}}
                @note={{total.organisations}}
                @value={{total.calls}}
              />
            {{/each}}
          </dl>

          <div class="apim-health__controls">
            <DFilterInput
              aria-label={{t "health.search"}}
              placeholder={{t "health.search"}}
              @filterAction={{this.type}}
              @icons={{hash left="magnifying-glass"}}
              @value={{this.search}}
            />
            <ApimFilters
              @filters={{this.filters}}
              @onChoose={{this.chooseFilter}}
            />
            <p class="apim-note" role="status">{{this.showing}}</p>
          </div>

          {{#if this.organisations}}
            <div class="apim-table-container">
              <table class="apim-table --health">
                <thead>
                  <tr>
                    <th class="--customer" scope="col">
                      {{t "health.columns.organisation"}}
                    </th>
                    <th class="--agreed" scope="col">{{t "agreed.label"}}</th>
                    <th class="--calls" scope="col">
                      {{t "health.columns.calls"}}
                      {{#if this.compared}}
                        <span class="apim-table__about">
                          {{t "health.compared"}}
                        </span>
                      {{/if}}
                    </th>
                    <th class="--limit" scope="col">
                      {{t "health.columns.limit"}}
                      <span class="apim-table__about">
                        {{this.limitsSince}}
                      </span>
                    </th>
                    <th class="--next" scope="col">
                      {{t "health.columns.next"}}
                    </th>
                  </tr>
                </thead>
                <tbody>
                  {{#each this.organisations key="id" as |organisation|}}
                    <tr data-key-id={{organisation.id}}>
                      <td class="--customer">
                        {{#if (several organisation)}}
                          <strong>{{wrapAddress organisation.name}}</strong>
                          <ul>
                            {{#each organisation.keys key="id" as |key|}}
                              <li>
                                <button
                                  class="apim-link"
                                  type="button"
                                  {{on "click" (fn this.open key)}}
                                >{{wrapAddress key.title}}</button>
                              </li>
                            {{/each}}
                          </ul>
                        {{else}}
                          {{#each organisation.keys as |key|}}
                            <button
                              class="apim-link"
                              type="button"
                              {{on "click" (fn this.open key)}}
                            >{{wrapAddress organisation.name}}</button>
                          {{/each}}
                        {{/if}}
                        {{#each organisation.purposes as |purpose|}}
                          <p>{{purpose}}</p>
                        {{/each}}
                        {{#unless (contactShown organisation)}}
                          <span class="apim-table__about">
                            {{#if organisation.contact}}
                              <a
                                href={{mailtoLink organisation.contact}}
                              >{{wrapAddress organisation.contact}}</a>
                            {{else}}
                              {{#let (groupOwner organisation) as |group|}}
                                {{#if group}}
                                  <a href={{groupUrl group}}>
                                    {{~t
                                      "health.group_members"
                                      group=group.name
                                    ~}}
                                  </a>
                                {{else}}
                                  {{t "health.no_contact"}}
                                {{/if}}
                              {{/let}}
                            {{/if}}
                          </span>
                        {{/unless}}
                      </td>
                      <td class="--agreed">
                        {{agreed organisation}}
                        {{#each (plans organisation) as |plan|}}
                          <span class="apim-table__about">{{plan}}</span>
                        {{/each}}
                      </td>
                      <td class="--calls">
                        <div class="apim-health__calls">
                          <ApimMonthBars
                            @calls={{organisation.months}}
                            @months={{this.data.months}}
                          />
                          <div>
                            <span class="apim-table__wide">
                              {{formatNumber organisation.calls}}
                            </span>
                            <span class="apim-table__narrow">
                              {{calls organisation}}
                            </span>
                            <span class="apim-table__about">
                              {{change organisation}}
                            </span>
                          </div>
                        </div>
                      </td>
                      <td class="--limit">
                        {{#if organisation.limit}}
                          <ApimMeter
                            @allowance={{organisation.limit}}
                            @text={{limit organisation}}
                          />
                          <span class="apim-table__about">
                            {{limit organisation}}
                          </span>
                        {{else}}
                          <span class="apim-table__about">
                            {{t "health.no_limit"}}
                          </span>
                        {{/if}}
                      </td>
                      <td class="--next">
                        {{#each organisation.steps key="kind" as |step|}}
                          <div class="apim-health__step">
                            <strong>{{step.title}}</strong>
                            {{#each step.reasons as |reason|}}
                              <p>{{reason}}</p>
                            {{/each}}
                          </div>
                        {{/each}}
                        {{#if organisation.note}}
                          <ApimNote
                            @note={{organisation.note}}
                            @withoutDate={{true}}
                          />
                        {{/if}}
                        {{#if organisation.hidden_until}}
                          <p class="apim-note">{{hidden organisation}}</p>
                        {{else if (not organisation.steps)}}
                          <span class="apim-table__about">
                            {{t "health.nothing"}}
                          </span>
                        {{/if}}
                      </td>
                    </tr>
                  {{/each}}
                </tbody>
              </table>
            </div>
          {{else}}
            <p class="apim-note">{{t "health.no_matches"}}</p>
          {{/if}}
        {{/if}}
      </section>
    </div>
  </template>
}
