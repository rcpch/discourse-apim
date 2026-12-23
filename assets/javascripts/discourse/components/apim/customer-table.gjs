import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import DButton from "discourse/ui-kit/d-button";
import DFilterInput from "discourse/ui-kit/d-filter-input";
import DNativeSelect from "discourse/ui-kit/d-native-select";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import {
  agreedWith,
  describeChange,
  describeLastCall,
  focusAfterRender,
  formatNumber,
  percentOf,
  t,
  whoAndWhat,
} from "../../lib/apim.js";
import ApimMeter from "./meter.gjs";
import ApimStatus from "./status.gjs";

const PAGE_SIZE = 25;
const HIGH_REJECTED_SHARE = 0.2;
const NO_PLAN = "none";
const AGREED = ["paying", "free", "ours", "unknown"];

const FILTERS = {
  all: () => true,
  attention: (key) => key.needs_attention,
  over_guide: (key) => key.status === "over_guide",
  no_owner: (key) => !key.owner,
  no_purpose: (key) => !key.purpose,
  idle: (key) => key.status === "idle",
  never_used: (key) => key.status === "never_used",
  suspended: (key) => key.status === "suspended",
};

const COLUMNS = {
  customer: (key) => key.customer.toLowerCase(),
  status: (key) => key.status,
  calls: (key) => key.calls,
  rejected: (key) => (key.calls ? key.rejected / key.calls : 0),
  limit: (key) =>
    key.allowance ? key.allowance.used / key.allowance.limit : -1,
  last_call: (key) => key.last_called_at ?? "",
};

// The rest all come from Azure's logs, which we might not be able to read
const WITHOUT_USAGE = ["customer", "status"];

const columnLabel = (column) => t(`dashboard.columns.${column}`);
const agreedLabel = (agreed) => t(`agreed.${agreed}`);
// Free is what most people would expect
const agreedTag = (key) =>
  ["paying", "ours"].includes(agreedWith(key))
    ? agreedLabel(agreedWith(key))
    : null;
const calls = (key) => t("dashboard.calls", { calls: formatNumber(key.calls) });
const change = (key) =>
  describeChange(key.calls, key.previous_calls, "dashboard");
const rejected = (key) =>
  key.calls ? `${percentOf(key.rejected, key.calls)}%` : "–";
const highRejected = (key) =>
  key.calls && key.rejected / key.calls >= HIGH_REJECTED_SHARE;
const limit = ({ allowance }) =>
  t(allowance.enforced ? "dashboard.limit_blocks" : "dashboard.limit_guide", {
    percent: formatNumber(allowance.percent),
    limit: formatNumber(allowance.limit),
  });

export default class ApimCustomerTable extends Component {
  @tracked filter = "all";

  @tracked plan = null;
  @tracked agreed = null;
  @tracked search = "";
  @tracked sort = "calls";
  @tracked ascending = false;
  @tracked shown = PAGE_SIZE;

  get columns() {
    return this.args.usageKnown ? Object.keys(COLUMNS) : WITHOUT_USAGE;
  }

  // Everything except the status filter, so its counts match what choosing it shows
  get searched() {
    const terms = this.search.trim().toLowerCase();

    return this.args.keys.filter((key) => {
      if (this.plan && String(key.plan_id ?? NO_PLAN) !== this.plan) {
        return false;
      }

      if (this.agreed && agreedWith(key) !== this.agreed) {
        return false;
      }

      return (
        !terms ||
        [
          key.customer,
          key.owner?.name,
          key.azure_name,
          key.azure_email,
          key.contact,
          key.organisation,
          key.purpose,
          key.label,
          key.reference,
          key.name,
        ].some((value) => value?.toLowerCase().includes(terms))
      );
    });
  }

  get filters() {
    return Object.entries(FILTERS)
      .map(([id, matches]) => ({
        id,
        count: this.searched.filter(matches).length,
        used: this.args.keys.some(matches),
      }))
      .filter(({ id, used }) => used || id === "all" || id === this.filter)
      .map(({ id, count }) => ({
        id,
        selected: id === this.filter,
        label: `${t(`dashboard.filters.${id}`)} (${formatNumber(count)})`,
      }));
  }

  get matches() {
    const value = COLUMNS[this.sort];
    const direction = this.ascending ? 1 : -1;

    return this.searched.filter(FILTERS[this.filter]).sort((a, b) => {
      const [x, y] = [value(a), value(b)];
      return (x > y ? 1 : x < y ? -1 : 0) * direction || b.calls - a.calls;
    });
  }

  get rows() {
    return this.matches.slice(0, this.shown);
  }

  get moreLabel() {
    const more = Math.min(this.matches.length - this.shown, PAGE_SIZE);
    return more > 0 ? t("dashboard.show_more", { count: more }) : null;
  }

  get hasKeysWithoutPlan() {
    return this.args.keys.some((key) => !key.plan_id);
  }

  @action
  ariaSort(column) {
    if (column !== this.sort) {
      return "none";
    }

    return this.ascending ? "ascending" : "descending";
  }

  @action
  sortIcon(column) {
    if (column === this.sort) {
      return this.ascending ? "arrow-up" : "arrow-down";
    }
  }

  @action
  sortBy(column) {
    if (this.sort === column) {
      this.ascending = !this.ascending;
    } else {
      this.sort = column;
      this.ascending = column === "customer";
    }
  }

  @action
  chooseFilter(filter) {
    this.filter = filter;
    this.shown = PAGE_SIZE;
  }

  @action
  choosePlan(plan) {
    this.plan = plan;
    this.shown = PAGE_SIZE;
  }

  @action
  chooseAgreed(agreed) {
    this.agreed = agreed;
    this.shown = PAGE_SIZE;
  }

  @action
  type(event) {
    this.search = event.target.value;
    this.shown = PAGE_SIZE;
  }

  @action
  showMore() {
    const next = this.matches[this.shown];
    this.shown += PAGE_SIZE;
    focusAfterRender(`[data-key-id="${next.id}"] .apim-link`);
  }

  <template>
    <section class="apim-customers">
      <h2>{{t "dashboard.customers"}}</h2>

      <div class="apim-customers__controls">
        <DFilterInput
          aria-label={{t "dashboard.search"}}
          placeholder={{t "dashboard.search"}}
          @filterAction={{this.type}}
          @icons={{hash left="magnifying-glass"}}
          @value={{this.search}}
        />
        <DNativeSelect
          aria-label={{t "dashboard.details.plan"}}
          @nonePlaceholder={{t "dashboard.plan_all"}}
          @onChange={{this.choosePlan}}
          @value={{this.plan}}
          as |select|
        >
          {{#each @plans as |plan|}}
            <select.Option @value={{plan.id}}>{{plan.name}}</select.Option>
          {{/each}}
          {{#if this.hasKeysWithoutPlan}}
            <select.Option @value="none">
              {{t "dashboard.plan_none"}}
            </select.Option>
          {{/if}}
        </DNativeSelect>
        <DNativeSelect
          aria-label={{t "agreed.label"}}
          class="apim-customers__agreed"
          @nonePlaceholder={{t "agreed.all"}}
          @onChange={{this.chooseAgreed}}
          @value={{this.agreed}}
          as |select|
        >
          {{#each AGREED as |agreed|}}
            <select.Option @value={{agreed}}>
              {{agreedLabel agreed}}
            </select.Option>
          {{/each}}
        </DNativeSelect>
      </div>

      <div
        aria-label={{t "dashboard.filters.label"}}
        class="apim-customers__filters"
        role="group"
      >
        {{#each this.filters key="id" as |filter|}}
          <DButton
            class="btn-small {{if filter.selected 'btn-primary' 'btn-default'}}"
            data-filter={{filter.id}}
            @action={{fn this.chooseFilter filter.id}}
            @ariaPressed={{filter.selected}}
            @translatedLabel={{filter.label}}
          />
        {{/each}}
      </div>

      {{#if this.rows}}
        <div class="apim-table-container">
          <table class="apim-table --customers">
            <thead>
              <tr>
                {{#each this.columns as |column|}}
                  <th
                    aria-sort={{this.ariaSort column}}
                    class="--{{column}}"
                    scope="col"
                  >
                    <button
                      class="apim-table__sort"
                      type="button"
                      {{on "click" (fn this.sortBy column)}}
                    >
                      {{columnLabel column}}
                      {{#let (this.sortIcon column) as |icon|}}
                        {{#if icon}}{{dIcon icon}}{{/if}}
                      {{/let}}
                    </button>
                  </th>
                {{/each}}
              </tr>
            </thead>
            <tbody>
              {{#each this.rows key="id" as |key|}}
                <tr data-key-id={{key.id}}>
                  <td class="--customer">
                    <button
                      class="apim-link"
                      type="button"
                      {{on "click" (fn @onOpen key)}}
                    >{{key.customer}}</button>
                    <span class="apim-table__about">
                      {{whoAndWhat key}}
                      {{#let (agreedTag key) as |tag|}}
                        {{#if tag}}
                          <span class="apim-table__tag">{{tag}}</span>
                        {{/if}}
                      {{/let}}
                      {{#unless key.owner}}
                        <span class="apim-table__tag">
                          {{t "dashboard.no_owner"}}
                        </span>
                      {{/unless}}
                    </span>
                    {{#if key.purpose}}
                      <span class="apim-table__purpose">{{key.purpose}}</span>
                    {{/if}}
                  </td>
                  <td class="--status"><ApimStatus
                      @status={{key.status}}
                    /></td>
                  {{#if @usageKnown}}
                    <td class="--calls">
                      <span class="apim-table__wide">
                        {{formatNumber key.calls}}
                      </span>
                      <span class="apim-table__narrow">{{calls key}}</span>
                      <span class="apim-table__about">{{change key}}</span>
                    </td>
                    <td
                      class="--rejected {{if (highRejected key) '--high'}}"
                    >{{rejected key}}</td>
                    <td class="--limit">
                      {{#if key.allowance}}
                        <ApimMeter
                          @allowance={{key.allowance}}
                          @text={{limit key}}
                        />
                        <span class="apim-table__about">{{limit key}}</span>
                      {{else}}
                        <span class="apim-table__wide">–</span>
                      {{/if}}
                    </td>
                    <td class="--last_call">{{describeLastCall key}}</td>
                  {{/if}}
                </tr>
              {{/each}}
            </tbody>
          </table>
        </div>

        {{#if this.moreLabel}}
          <DButton
            class="btn-default"
            @action={{this.showMore}}
            @translatedLabel={{this.moreLabel}}
          />
        {{/if}}
      {{else}}
        <p class="apim-note">{{t "dashboard.no_matches"}}</p>
      {{/if}}
    </section>
  </template>
}
