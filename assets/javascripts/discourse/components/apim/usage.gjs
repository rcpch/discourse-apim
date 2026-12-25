import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import {
  describeChange,
  formatDate,
  formatNumber,
  percentOf,
  sumDays,
  t,
} from "../../lib/apim.js";
import ApimEndpoints from "./endpoints.gjs";
import ApimFigure from "./figure.gjs";
import ApimProblems from "./problems.gjs";
import ApimUsageChart from "./usage-chart.gjs";
import ApimYears from "./years.gjs";

const RANGES = [30, 90, 365];

const rangeLabel = (range) => t(`usage.days_${range}`);

export default class ApimUsage extends Component {
  @tracked range = 30;

  // For any range but the first, which came with the page
  @tracked other = null;
  @tracked loading = false;
  ranges = RANGES;

  get days() {
    return this.other?.days ?? this.args.days;
  }

  get problems() {
    return this.other?.problems ?? this.args.problems;
  }

  get endpoints() {
    return this.other?.endpoints ?? this.args.endpoints;
  }

  get endpointsId() {
    return `apim-endpoints-${this.args.usageKey.id}`;
  }

  get problemsId() {
    return `apim-problems-${this.args.usageKey.id}`;
  }

  get problemsKnownFrom() {
    return this.other
      ? this.other.problems_known_from
      : this.args.problemsKnownFrom;
  }

  get totals() {
    return sumDays(this.days);
  }

  get calls() {
    return formatNumber(this.totals.calls);
  }

  get change() {
    const { calls, previous_calls } = this.args.usageKey;
    return this.range === 30 ? describeChange(calls, previous_calls) : null;
  }

  get rejected() {
    return formatNumber(this.totals.rejected);
  }

  get rejectedNote() {
    const { calls, rejected } = this.totals;
    return rejected ? `${percentOf(rejected, calls)}%` : null;
  }

  get average() {
    const { average_ms } = this.args.usageKey;

    return (
      this.range === 30 &&
      average_ms &&
      t("usage.milliseconds", { number: formatNumber(average_ms) })
    );
  }

  get yearFrom() {
    return t("usage.year_from", {
      date: formatDate(this.args.usageKey.year.from, { year: "numeric" }),
    });
  }

  get csvUrl() {
    return getURL(`/apim/keys/${this.args.usageKey.id}/usage.csv`);
  }

  @action
  async chooseRange(range) {
    if (this.loading || range === this.range) {
      return;
    }

    this.loading = true;

    try {
      this.other =
        range === 30
          ? null
          : await ajax(`/apim/keys/${this.args.usageKey.id}.json`, {
              data: { days: range },
            });
      this.range = range;
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.loading = false;
    }
  }

  <template>
    <div class="apim-usage">
      <div class="apim-usage__header">
        {{#if @inWindow}}
          <h2 class="apim-small-heading">{{t "usage.title"}}</h2>
        {{else}}
          <h4>{{t "usage.title"}}</h4>
        {{/if}}
        <div
          aria-label={{t "usage.range"}}
          class="apim-usage__ranges"
          role="group"
        >
          {{#each this.ranges as |range|}}
            <DButton
              class="btn-small
                {{if (eq range this.range) 'btn-primary' 'btn-default'}}"
              @action={{fn this.chooseRange range}}
              @ariaPressed={{eq range this.range}}
              @translatedLabel={{rangeLabel range}}
            />
          {{/each}}
        </div>
      </div>

      <dl class="apim-figures">
        <ApimFigure
          @label={{t "usage.calls"}}
          @note={{this.change}}
          @value={{this.calls}}
        />
        <ApimFigure
          @label={{t "usage.rejected"}}
          @note={{this.rejectedNote}}
          @value={{this.rejected}}
        />
        {{#if this.average}}
          <ApimFigure @label={{t "usage.average"}} @value={{this.average}} />
        {{/if}}
        {{#if @usageKey.year}}
          <ApimFigure
            @label={{t "usage.year"}}
            @note={{this.yearFrom}}
            @value={{formatNumber @usageKey.year.calls}}
          />
        {{/if}}
      </dl>

      {{#if this.totals.calls}}
        <ApimUsageChart
          @days={{this.days}}
          @knownFrom={{@usageKey.known_from}}
        />
      {{else}}
        <p class="apim-note">{{t "usage.none"}}</p>
      {{/if}}

      <a class="apim-usage__csv" data-auto-route="true" href={{this.csvUrl}}>
        {{dIcon "download"}}
        {{t "usage.csv"}}
      </a>

      <ApimYears @years={{@years}} />

      <ApimEndpoints @endpoints={{this.endpoints}} @id={{this.endpointsId}}>
        {{#if @inWindow}}
          <h2 class="apim-small-heading">{{t "endpoints.title"}}</h2>
        {{else}}
          <h4>{{t "endpoints.title"}}</h4>
        {{/if}}
      </ApimEndpoints>

      <ApimProblems
        @id={{this.problemsId}}
        @knownFrom={{this.problemsKnownFrom}}
        @problems={{this.problems}}
      >
        {{#if @inWindow}}
          <h2 class="apim-small-heading">{{t "problems.title"}}</h2>
        {{else}}
          <h4>{{t "problems.title"}}</h4>
        {{/if}}
      </ApimProblems>
    </div>
  </template>
}
