import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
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
import ApimMeter from "./meter.gjs";
import ApimMonthBars from "./month-bars.gjs";
import ApimNote from "./note.gjs";
import ApimOrganisationKeys from "./organisation-keys.gjs";
import ApimOrganisationList from "./organisation-list.gjs";
import ApimStaffHeader from "./staff-header.gjs";

const AGREED = ["paying", "free", "unknown"];

const matchesAgreed = (id) => (organisation) => agreedWith(organisation) === id;
const agreed = (organisation) => t(`agreed.${agreedWith(organisation)}`);
const plans = ({ keys }) => [...new Set(keys.map(({ name }) => name))];
const several = ({ keys }) => keys.length > 1;
// Some are only known by their address, so there's no need to say it twice
const contactShown = (organisation) =>
  (several(organisation)
    ? organisation.keys.map(({ title }) => title)
    : [organisation.name]
  ).includes(organisation.contact);
// Somebody to ask on the forum, unless it's only your own team looking after a key
const customerHere = ({ keys }) =>
  keys.map(({ owner }) => owner).find((owner) => owner && !owner.only_team);
const groupUrl = ({ name }) => getURL(`/g/${encodeURIComponent(name)}`);
const profileUrl = ({ name }) =>
  getURL(`/u/${encodeURIComponent(name.toLowerCase())}`);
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
    organisations: t("organisations.count", {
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
          !organisation.purposes.length ||
          agreedWith(organisation) === "unknown"
      )
    );
  }

  get figures() {
    const { organisations } = this.data;

    return [
      figure(t("health.total"), organisations),
      ...AGREED.map((id) =>
        figure(t(`agreed.${id}`), organisations.filter(matchesAgreed(id)))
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

  get filters() {
    return [
      {
        id: "to_do",
        label: t("health.to_do"),
        matches: ({ steps }) => steps.length,
      },
      ...AGREED.map((id) => ({
        id,
        label: t(`agreed.${id}`),
        matches: matchesAgreed(id),
      })),
    ];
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
      <ApimStaffHeader
        @apiProblems={{this.data.api_problems}}
        @toContact={{this.data.to_contact}}
      >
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

      <section class="apim-section">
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

          <ApimOrganisationList
            @filters={{this.filters}}
            @organisations={{this.data.organisations}}
            as |organisations|
          >
            <div class="apim-table-container">
              <table class="d-table apim-table">
                <thead class="d-table__header">
                  <tr class="d-table__row">
                    <th
                      class="d-table__header-cell apim-health__customer"
                      scope="col"
                    >
                      {{t "organisations.name"}}
                    </th>
                    <th
                      class="d-table__header-cell apim-health__agreed"
                      scope="col"
                    >{{t "agreed.label"}}</th>
                    <th
                      class="d-table__header-cell --number apim-health__calls"
                      scope="col"
                    >
                      {{t "health.columns.calls"}}
                      {{#if this.compared}}
                        <span class="apim-table__about">
                          {{t "health.compared"}}
                        </span>
                      {{/if}}
                    </th>
                    <th
                      class="d-table__header-cell apim-health__limit"
                      scope="col"
                    >
                      {{t "health.columns.limit"}}
                      <span class="apim-table__about">
                        {{this.limitsSince}}
                      </span>
                    </th>
                    <th class="d-table__header-cell" scope="col">
                      {{t "health.columns.next"}}
                    </th>
                  </tr>
                </thead>
                <tbody class="d-table__body">
                  {{#each organisations key="id" as |organisation|}}
                    <tr class="d-table__row" data-key-id={{organisation.id}}>
                      <td
                        class="d-table__cell --overview apim-health__customer"
                      >
                        <ApimOrganisationKeys
                          @onOpen={{this.open}}
                          @organisation={{organisation}}
                        />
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
                              {{#let (customerHere organisation) as |owner|}}
                                {{#if owner.is_group}}
                                  <a href={{groupUrl owner}}>
                                    {{~t
                                      "health.group_members"
                                      group=owner.name
                                    ~}}
                                  </a>
                                {{else if owner}}
                                  <a
                                    data-user-card={{owner.name}}
                                    href={{profileUrl owner}}
                                  >@{{owner.name}}</a>
                                {{else}}
                                  {{t "health.no_contact"}}
                                {{/if}}
                              {{/let}}
                            {{/if}}
                          </span>
                        {{/unless}}
                      </td>
                      <td class="d-table__cell --detail apim-health__agreed">
                        <span class="d-table__mobile-label">{{t
                            "agreed.label"
                          }}</span>
                        <div>
                          {{agreed organisation}}
                          {{#each (plans organisation) as |plan|}}
                            <span class="apim-table__about">{{plan}}</span>
                          {{/each}}
                        </div>
                      </td>
                      <td
                        class="d-table__cell --detail --number apim-health__calls"
                      >
                        <span class="d-table__mobile-label">
                          {{t "health.columns.calls"}}
                        </span>
                        <div class="apim-health__year">
                          <ApimMonthBars
                            @calls={{organisation.months}}
                            @months={{this.data.months}}
                          />
                          <div>
                            {{formatNumber organisation.calls}}
                            <span class="apim-table__about">
                              {{change organisation}}
                            </span>
                          </div>
                        </div>
                      </td>
                      <td class="d-table__cell --detail apim-health__limit">
                        <span class="d-table__mobile-label">
                          {{t "health.columns.limit"}}
                        </span>
                        <div>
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
                        </div>
                      </td>
                      <td class="d-table__cell">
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
          </ApimOrganisationList>
        {{/if}}
      </section>
    </div>
  </template>
}
