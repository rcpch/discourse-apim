import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import {
  ago,
  focusAfterRender,
  formatDate,
  formatDates,
  formatNumber,
  formatSeconds,
  percentOf,
  percentWorked,
  t,
} from "../../lib/apim.js";
import ApimDayBars from "./day-bars.gjs";
import ApimStaffHeader from "./staff-header.gjs";
import ApimStatus from "./status.gjs";

const MOST = 10;

const status = ({ status: id }) => t(`api_health.status.${id}`);
const since = (api) =>
  t("api_health.since", { date: formatDate(api.since, { year: "numeric" }) });
const worked = ({ calls, failed }) =>
  t("api_health.percent", { percent: percentWorked(failed, calls) });
const failures = ({ failed }) =>
  t("api_health.failed", { count: failed, number: formatNumber(failed) });
const usually = ({ usual_ms }) =>
  t("api_health.usually", { time: formatSeconds(usual_ms) });
const quick = ({ calls, slow }) =>
  t("api_health.quick", { percent: percentWorked(slow, calls) });
const when = ({ from, to, current }) =>
  current
    ? t("api_health.since_date", {
        date: formatDate(from, { year: "numeric" }),
      })
    : formatDates(from, to);

function whatHappened(problem) {
  if (problem.kind === "slow") {
    return t("api_health.slow", {
      average: formatSeconds(problem.average_ms),
      usual: formatSeconds(problem.usual_ms),
    });
  }

  return t("api_health.failing", {
    percent: percentOf(problem.failed, problem.calls),
    failed: formatNumber(problem.failed),
    calls: formatNumber(problem.calls),
  });
}

function whoFor({ kind, from, to, keys_failed: failed, keys_used: count }) {
  if (kind === "slow") {
    return null;
  }

  return t(from === to ? "api_health.keys" : "api_health.keys_worst_day", {
    count,
    failed: formatNumber(failed),
    number: formatNumber(count),
  });
}

// How each of your APIs is doing, compared with how it usually does
export default class ApimApiHealth extends Component {
  @tracked showAll = false;

  exportUrl = getURL("/apim/api-health.csv");

  get updated() {
    const { synced_at } = this.args.data;
    return synced_at ? t("updated", { ago: ago(synced_at) }) : null;
  }

  get knownFrom() {
    const { known_from } = this.args.data;
    return known_from
      ? t("usage.known_from", {
          date: formatDate(known_from, { year: "numeric" }),
        })
      : null;
  }

  get problems() {
    const { problems } = this.args.data;
    return this.showAll ? problems : problems.slice(0, MOST);
  }

  get moreLabel() {
    const count = this.args.data.problems.length - this.problems.length;
    return count ? t("problems.show_more", { count }) : null;
  }

  @action
  more() {
    this.showAll = true;
    focusAfterRender(`[data-problem]:nth-child(${MOST + 1})`);
  }

  <template>
    <div class="apim-page apim-dashboard apim-api-health">
      <ApimStaffHeader
        @apiProblems={{@data.api_problems}}
        @toContact={{@data.to_contact}}
      >
        {{#if this.updated}}
          <span class="apim-note">{{this.updated}}</span>
        {{/if}}
        {{#if @data.apis}}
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

      {{#if @data.apis}}
        <section class="apim-section">
          <div>
            <h2>{{t "api_health.heading"}}</h2>
            <p class="apim-note">
              {{t "api_health.about"}}
              {{this.knownFrom}}
            </p>
            <p class="apim-note">
              {{t
                (if
                  @data.failures_known
                  "api_health.about_failed"
                  "api_health.failures_unknown"
                )
              }}
            </p>
          </div>

          <table class="d-table apim-table">
            <thead class="d-table__header">
              <tr class="d-table__row">
                <th class="d-table__header-cell" scope="col">
                  {{t "api_health.columns.api"}}
                </th>
                <th class="d-table__header-cell" scope="col">
                  {{t "api_health.columns.days"}}
                </th>
                <th class="d-table__header-cell --number" scope="col">
                  {{t "api_health.columns.calls"}}
                </th>
                {{#if @data.failures_known}}
                  <th class="d-table__header-cell --number" scope="col">
                    {{t "api_health.columns.worked"}}
                  </th>
                {{/if}}
                <th class="d-table__header-cell --number" scope="col">
                  {{t "api_health.columns.average"}}
                </th>
              </tr>
            </thead>
            <tbody class="d-table__body">
              {{#each @data.apis key="id" as |api|}}
                <tr class="d-table__row" data-api={{api.id}}>
                  <td class="d-table__cell --overview">
                    <a href={{getURL api.path}}>{{api.name}}</a>
                    <p>
                      <ApimStatus @status={{api.status}} @text={{status api}} />
                      {{#if api.since}}
                        <span class="apim-note">{{since api}}</span>
                      {{/if}}
                    </p>
                  </td>
                  <td class="d-table__cell --detail">
                    <span class="d-table__mobile-label">
                      {{t "api_health.columns.days"}}
                    </span>
                    <div class="apim-api-health__bars">
                      <ApimDayBars @days={{api.days}} @usual={{api.usual_ms}} />
                    </div>
                  </td>
                  <td class="d-table__cell --detail --number">
                    <span class="d-table__mobile-label">
                      {{t "api_health.columns.calls"}}
                    </span>
                    {{formatNumber api.calls}}
                  </td>
                  {{#if @data.failures_known}}
                    <td
                      class="d-table__cell --number
                        {{if api.calls '--detail' '--empty'}}"
                    >
                      {{#if api.calls}}
                        <span class="d-table__mobile-label">
                          {{t "api_health.columns.worked"}}
                        </span>
                        <div>
                          {{worked api}}
                          {{#if api.failed}}
                            <p class="apim-note">{{failures api}}</p>
                          {{/if}}
                        </div>
                      {{/if}}
                    </td>
                  {{/if}}
                  <td
                    class="d-table__cell --number
                      {{if api.calls '--detail' '--empty'}}"
                  >
                    {{#if api.calls}}
                      <span class="d-table__mobile-label">
                        {{t "api_health.columns.average"}}
                      </span>
                      <div>
                        {{formatSeconds api.average_ms}}
                        {{#if api.usual_ms}}
                          <p class="apim-note">{{usually api}}</p>
                        {{/if}}
                        {{#if @data.failures_known}}
                          <p class="apim-note apim-api-health__quick">
                            {{quick api}}
                          </p>
                        {{/if}}
                      </div>
                    {{/if}}
                  </td>
                </tr>
              {{/each}}
            </tbody>
          </table>
        </section>

        <section class="apim-section">
          <div>
            <h2>{{t "api_health.problems"}}</h2>
            <p class="apim-note">{{t "api_health.problems_about"}}</p>
          </div>
          {{#if this.problems}}
            <table class="d-table apim-table">
              <thead class="d-table__header">
                <tr class="d-table__row">
                  <th class="d-table__header-cell" scope="col">
                    {{t "api_health.columns.api"}}
                  </th>
                  <th class="d-table__header-cell" scope="col">
                    {{t "api_health.columns.when"}}
                  </th>
                  <th class="d-table__header-cell" scope="col">
                    {{t "api_health.columns.what"}}
                  </th>
                </tr>
              </thead>
              <tbody class="d-table__body">
                {{#each this.problems as |problem|}}
                  <tr
                    class="d-table__row"
                    data-problem={{problem.kind}}
                    tabindex="-1"
                  >
                    <td class="d-table__cell --overview">{{problem.api}}</td>
                    <td class="d-table__cell --detail">
                      <span class="d-table__mobile-label">
                        {{t "api_health.columns.when"}}
                      </span>
                      {{when problem}}
                    </td>
                    <td class="d-table__cell --detail">
                      <div>
                        {{whatHappened problem}}
                        {{whoFor problem}}
                      </div>
                    </td>
                  </tr>
                {{/each}}
              </tbody>
            </table>
            {{#if this.moreLabel}}
              <div>
                <DButton
                  class="btn-default"
                  @action={{this.more}}
                  @translatedLabel={{this.moreLabel}}
                />
              </div>
            {{/if}}
          {{else}}
            <p>{{t "api_health.no_problems"}}</p>
          {{/if}}
        </section>
      {{else}}
        <p class="apim-note">
          {{t (if @data.ready "api_health.none" "follow_up.not_ready")}}
        </p>
      {{/if}}
    </div>
  </template>
}
