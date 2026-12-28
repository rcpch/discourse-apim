import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { cancel } from "@ember/runloop";
import { service } from "@ember/service";
import withEventValue from "discourse/helpers/with-event-value";
import discourseDebounce from "discourse/lib/debounce";
import { INPUT_DELAY } from "discourse/lib/environment";
import getURL from "discourse/lib/get-url";
import DiscourseURL, {
  applyQueryParams,
  searchParamsFromPath,
} from "discourse/lib/url";
import DButton from "discourse/ui-kit/d-button";
import DFilterControls from "discourse/ui-kit/d-filter-controls";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import {
  agreedWith,
  focusAfterRender,
  formatNumber,
  needsOwner,
  t,
} from "../../lib/apim.js";
import ApimCustomerRow from "./customer-row.gjs";
import ApimFilters from "./filters.gjs";
import ApimKeySearch from "./key-search.gjs";

const PAGE_SIZE = 25;
const ALL = "all";
const NO_PLAN = "none";
const AGREED = ["paying", "free", "ours", "unknown"];

// They have the same names in the page's address
const NO_FILTERS = {
  q: "",
  plan: ALL,
  agreed: ALL,
  api: ALL,
  min_calls: "",
  max_calls: "",
  show: ALL,
};

const SHOW = {
  all: () => true,
  attention: (key) => key.needs_attention,
  over_guide: (key) => key.status === "over_guide",
  needs_owner: needsOwner,
  invited: (key) => key.invited,
  asked_to_replace: (key) => key.notice?.kind === "replacement_due",
  replacing: (key) => key.replacing_since,
  not_replaced: (key) =>
    key.notice?.kind === "replacement_due" && key.notice.overdue,
  replaced: (key) => key.replaced_at,
  asked_if_needed: (key) => key.idle_check?.state === "waiting",
  unanswered: (key) => key.idle_check?.state === "overdue",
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

// Azure's keys look like this
const LIKE_A_KEY = /[a-z0-9]{32}/i;

// The rest need usage figures, which we might not have yet
const WITHOUT_USAGE = ["customer", "status"];

const NUMBERS = ["calls", "rejected"];

// There isn't always room for these, and they're in the window that opens from each row
const LEAST_NEEDED = ["rejected", "last_call"];

const columnClass = (column) =>
  [
    NUMBERS.includes(column) && "--number",
    LEAST_NEEDED.includes(column) && "--least-needed",
  ]
    .filter(Boolean)
    .join(" ");
const columnLabel = (column) => t(`dashboard.columns.${column}`);

const words = (key) => [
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
];

// The whole list, which the rest of these narrow down
export default class ApimCustomerTable extends Component {
  @service a11y;
  @service capabilities;
  @service router;

  @tracked ascending = false;
  @tracked filters = this.#linkedFilters;
  @tracked identified = null;
  @tracked shown = PAGE_SIZE;
  @tracked sort = "calls";

  linkedSearch = this.filters.q;
  #settling;

  willDestroy() {
    super.willDestroy(...arguments);
    cancel(this.#settling);
  }

  get columns() {
    return this.args.usageKnown ? Object.keys(COLUMNS) : WITHOUT_USAGE;
  }

  get dropdowns() {
    const { apis, keys, plans } = this.args;
    const dropdowns = {
      plan: [
        { value: ALL, label: t("dashboard.plan_all") },
        ...plans.map(({ id, name }) => ({ value: String(id), label: name })),
      ],
      agreed: [
        { value: ALL, label: t("agreed.all") },
        ...AGREED.map((id) => ({ value: id, label: t(`agreed.${id}`) })),
      ],
    };

    if (keys.some((key) => !key.plan_id)) {
      dropdowns.plan.push({
        value: NO_PLAN,
        label: t("dashboard.plan_none"),
      });
    }

    if (apis.length > 1) {
      dropdowns.api = [
        { value: ALL, label: t("dashboard.api_all") },
        ...apis.map(({ id, name }) => ({ value: id, label: name })),
      ];
    }

    return dropdowns;
  }

  // On a phone they'd push the list off the screen, unless some are already in use
  get dropdownsStartOpen() {
    const { plan, agreed, api, min_calls, max_calls } = this.filters;

    return (
      this.capabilities.viewport.sm ||
      this.#anyOf({ plan, agreed, api, min_calls, max_calls })
    );
  }

  // Discourse's own filters already know about the rest
  get otherFiltersUsed() {
    const { min_calls, max_calls, show } = this.filters;
    return this.#anyOf({ min_calls, max_calls, show });
  }

  get choices() {
    return Object.entries(SHOW)
      .map(([id, matches]) => ({
        id,
        count: this.found.filter(matches).length,
        used: this.args.keys.some(matches),
      }))
      .filter(({ id, used }) => used || [ALL, this.filters.show].includes(id))
      .map(({ id, count }) => ({
        id,
        selected: id === this.filters.show,
        label: `${t(`dashboard.filters.${id}`)} (${formatNumber(count)})`,
      }));
  }

  // If that's what they've searched for, instead of the name of something
  @cached
  get pastedKey() {
    const text = this.filters.q.trim();
    return LIKE_A_KEY.test(text) &&
      !this.args.keys.some((key) => this.#mentions(key, text))
      ? text
      : null;
  }

  // Everything except what to show, so that the count for each choice matches what it leaves
  @cached
  get found() {
    if (this.pastedKey) {
      const { apiKey, id } = this.identified ?? {};
      return this.args.keys.filter(
        (key) => apiKey === this.pastedKey && key.id === id
      );
    }

    const { q, plan, agreed, api, min_calls, max_calls } = this.filters;
    const callable = this.args.apis.find(({ id }) => id === api);

    return this.args.keys.filter(
      (key) =>
        (plan === ALL || String(key.plan_id ?? NO_PLAN) === plan) &&
        (agreed === ALL || agreedWith(key) === agreed) &&
        (!callable ||
          callable.plan_ids.includes(key.plan_id) ||
          callable.key_ids.includes(key.id)) &&
        // Nothing is above or below a blank one
        !(key.calls < parseFloat(min_calls)) &&
        !(key.calls > parseFloat(max_calls)) &&
        this.#mentions(key, q.trim())
    );
  }

  @cached
  get matches() {
    if (this.pastedKey) {
      return this.found;
    }

    const value = COLUMNS[this.sort];
    const direction = this.ascending ? 1 : -1;

    return this.found
      .filter(SHOW[this.filters.show] ?? SHOW.all)
      .sort((a, b) => {
        const [x, y] = [value(a), value(b)];
        return (
          (x > y ? 1 : x < y ? -1 : 0) * direction ||
          b.calls - a.calls ||
          a.customer.localeCompare(b.customer)
        );
      });
  }

  get rows() {
    return this.matches.slice(0, this.shown);
  }

  get showing() {
    const count = this.args.keys.length;
    const shown = this.matches.length;

    return t(shown < count ? "dashboard.showing" : "dashboard.showing_all", {
      count,
      number: formatNumber(count),
      shown: formatNumber(shown),
    });
  }

  // Offered once they've chosen to see the keys that customers can't, as it's no use for others
  get canInvite() {
    return (
      this.args.onInvite &&
      this.filters.show === "needs_owner" &&
      this.matches.some(({ invite_email }) => invite_email)
    );
  }

  // Offered beside the ones that nobody's using, and once the date they were given has gone
  get canAskIfNeeded() {
    return (
      ["idle", "never_used"].includes(this.filters.show) &&
      this.matches.some(({ unused }) => unused?.contact)
    );
  }

  get canAskToReplace() {
    return this.matches.some(({ can_ask_to_replace }) => can_ask_to_replace);
  }

  get canReplaceUnused() {
    return (
      ["idle", "never_used"].includes(this.filters.show) &&
      this.matches.some(({ unused }) => unused?.for_a_year)
    );
  }

  get canRetire() {
    return this.args.onRetire && this.filters.show === "unanswered";
  }

  get canContact() {
    return this.matches.some((key) => agreedWith(key) !== "ours");
  }

  get moreLabel() {
    const more = Math.min(this.matches.length - this.shown, PAGE_SIZE);
    return more > 0 ? t("dashboard.show_more", { count: more }) : null;
  }

  get downloadUrl() {
    const url = getURL("/apim/dashboard/customers.csv");
    return this.matches.length < this.args.keys.length
      ? `${url}?ids=${this.matches.map(({ id }) => id).join(",")}`
      : url;
  }

  // So that a filtered list can be bookmarked, or sent to somebody else
  get #linkedFilters() {
    const params = searchParamsFromPath(this.router.currentURL);

    return Object.fromEntries(
      Object.entries(NO_FILTERS).map(([name, unset]) => [
        name,
        params.get(name) ?? unset,
      ])
    );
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
  change(name, value) {
    this.#update({ ...this.filters, [name]: value });
  }

  @action
  identify(id) {
    this.identified = { apiKey: this.pastedKey, id };
  }

  @action
  reset() {
    this.#update(NO_FILTERS);
  }

  @action
  showMore() {
    const next = this.matches[this.shown];
    this.shown += PAGE_SIZE;
    focusAfterRender(`[data-key-id="${next.id}"] .apim-link`);
  }

  settle() {
    if (!this.pastedKey) {
      this.a11y.announce(this.showing);
    }

    // Browsers and servers keep a record of addresses, so a key that's been pasted in stays out
    const params = Object.entries(this.filters).map(([name, value]) => [
      name,
      value === NO_FILTERS[name] || LIKE_A_KEY.test(value) ? null : value,
    ]);
    DiscourseURL.replaceState(
      applyQueryParams(this.router.currentURL, Object.fromEntries(params))
    );
  }

  #mentions(key, text) {
    const terms = text.toLowerCase();
    return (
      !terms || words(key).some((word) => word?.toLowerCase().includes(terms))
    );
  }

  #anyOf(filters) {
    return Object.entries(filters).some(
      ([name, value]) => value !== NO_FILTERS[name]
    );
  }

  #update(filters) {
    this.filters = filters;
    this.shown = PAGE_SIZE;
    this.#settling = discourseDebounce(this, this.settle, INPUT_DELAY);
  }

  <template>
    <section class="apim-section apim-customers">
      <h2>{{t "dashboard.customers"}}</h2>

      {{#if @keys}}
        <DFilterControls
          @additionalFiltersActive={{this.otherFiltersUsed}}
          @array={{this.matches}}
          @dropdownOptions={{this.dropdowns}}
          @dropdownValue={{this.filters}}
          @filterDropdownsExpanded={{this.dropdownsStartOpen}}
          @initialTextFilter={{this.linkedSearch}}
          @inputPlaceholder={{t "dashboard.search"}}
          @noResultsMessage={{t "dashboard.no_matches"}}
          @onDropdownFilterChange={{this.change}}
          @onResetFilters={{this.reset}}
          @onTextFilterChange={{withEventValue (fn this.change "q")}}
          @showNoResults={{not this.pastedKey}}
        >
          <:additionalFilters>
            {{#if @usageKnown}}
              <div
                aria-labelledby="apim-customers-calls"
                class="apim-customers__calls"
                role="group"
              >
                <span id="apim-customers-calls">
                  {{t "dashboard.columns.calls"}}
                </span>
                <input
                  aria-label={{t "dashboard.min_calls"}}
                  min="0"
                  placeholder={{t "dashboard.min_calls"}}
                  type="number"
                  value={{this.filters.min_calls}}
                  {{on "input" (withEventValue (fn this.change "min_calls"))}}
                />
                <span aria-hidden="true">{{t "dashboard.calls_to"}}</span>
                <input
                  aria-label={{t "dashboard.max_calls"}}
                  min="0"
                  placeholder={{t "dashboard.max_calls"}}
                  type="number"
                  value={{this.filters.max_calls}}
                  {{on "input" (withEventValue (fn this.change "max_calls"))}}
                />
              </div>
            {{/if}}
          </:additionalFilters>

          <:aboveContent>
            <ApimFilters
              @filters={{this.choices}}
              @onChoose={{fn this.change "show"}}
            />
            <div class="apim-customers__found">
              {{#if this.pastedKey}}
                {{! Starts again for each one, so the last one's answer doesn't stay }}
                {{#each (array this.pastedKey) key="@identity" as |apiKey|}}
                  <ApimKeySearch
                    @apiKey={{apiKey}}
                    @keyCount={{@keys.length}}
                    @onFind={{this.identify}}
                  />
                {{/each}}
              {{else}}
                <span class="apim-note">{{this.showing}}</span>
              {{/if}}
              {{#if this.matches}}
                <div class="apim-actions">
                  {{#if this.canInvite}}
                    <DButton
                      class="btn-default apim-customers__invite"
                      @action={{fn @onInvite this.matches}}
                      @icon="envelope"
                      @label="discourse_apim.owner_invite.start"
                    />
                  {{/if}}
                  {{#if this.canAskIfNeeded}}
                    <DButton
                      class="btn-default apim-customers__ask"
                      @action={{fn @onAskIfNeeded this.matches}}
                      @icon="circle-question"
                      @label="discourse_apim.idle_check.ask"
                    />
                  {{/if}}
                  {{#if this.canReplaceUnused}}
                    <DButton
                      class="btn-default apim-customers__replace-unused"
                      @action={{fn @onReplaceUnused this.matches}}
                      @icon="rotate"
                      @label="discourse_apim.bulk_replace.unused"
                    />
                  {{else if this.canAskToReplace}}
                    <DButton
                      class="btn-default apim-customers__ask-to-replace"
                      @action={{fn @onAskToReplace this.matches}}
                      @icon="rotate"
                      @label="discourse_apim.bulk_replace.ask"
                    />
                  {{/if}}
                  {{#if this.canRetire}}
                    <DButton
                      class="btn-default apim-customers__retire"
                      @action={{fn @onRetire this.matches}}
                      @icon="circle-pause"
                      @label="discourse_apim.idle_check.retire"
                    />
                  {{/if}}
                  {{#if this.canContact}}
                    <DButton
                      class="btn-default apim-customers__contact"
                      @action={{fn @onContact this.matches}}
                      @icon="comment"
                      @label="discourse_apim.contact_customers.title"
                    />
                  {{/if}}
                  <a
                    class="btn btn-default btn-icon-text"
                    data-auto-route="true"
                    href={{this.downloadUrl}}
                  >
                    {{dIcon "download"}}
                    <span class="d-button-label">{{t "dashboard.export"}}</span>
                  </a>
                </div>
              {{/if}}
            </div>
          </:aboveContent>

          <:content>
            <div class="apim-table-container">
              <table class="d-table apim-table">
                <thead class="d-table__header">
                  <tr class="d-table__row">
                    {{#each this.columns as |column|}}
                      <th
                        aria-sort={{this.ariaSort column}}
                        class="d-table__header-cell {{columnClass column}}"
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
                <tbody class="d-table__body">
                  {{#each this.rows key="id" as |key|}}
                    <ApimCustomerRow
                      @apiKey={{key}}
                      @onOpen={{@onOpen}}
                      @usageKnown={{@usageKnown}}
                    />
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
          </:content>
        </DFilterControls>
      {{else}}
        <p class="apim-note">{{t "dashboard.no_keys"}}</p>
      {{/if}}
    </section>
  </template>
}
