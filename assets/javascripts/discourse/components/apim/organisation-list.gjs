import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import discourseDebounce from "discourse/lib/debounce";
import { INPUT_DELAY } from "discourse/lib/environment";
import DFilterInput from "discourse/ui-kit/d-filter-input";
import { formatNumber, t } from "../../lib/apim.js";
import ApimFilters from "./filters.gjs";

const ALL = "all";

const words = ({ name, contact, keys }) =>
  [
    name,
    contact,
    ...keys.flatMap((key) => [
      key.customer,
      key.azure_email,
      key.name,
      key.purpose,
    ]),
  ].filter(Boolean);

// Organisations to search and filter. Each filter has an id, a label and a function that says
// which ones it's for.
export default class ApimOrganisationList extends Component {
  @service a11y;

  @tracked chosen = ALL;
  @tracked search = "";

  get filters() {
    return this.#filters
      .map(({ id, label, matches }) => ({
        id,
        label,
        count: this.#searched.filter(matches).length,
        used: this.args.organisations.some(matches),
      }))
      .filter(({ id, used }) => used || id === this.chosen)
      .map(({ id, label, count }) => ({
        id,
        selected: id === this.chosen,
        label: `${label} (${formatNumber(count)})`,
      }));
  }

  get organisations() {
    const { matches } = this.#filters.find(({ id }) => id === this.chosen);
    return this.#searched.filter(matches);
  }

  get showing() {
    return this.organisations.length < this.args.organisations.length
      ? this.#count
      : null;
  }

  get #filters() {
    return [
      { id: ALL, label: t("organisations.all"), matches: () => true },
      ...this.args.filters,
    ];
  }

  // Everything except the filter, so its counts match what choosing it shows
  get #searched() {
    const terms = this.search.trim().toLowerCase();

    return this.args.organisations.filter((organisation) =>
      words(organisation).some((word) => word.toLowerCase().includes(terms))
    );
  }

  get #count() {
    const count = this.args.organisations.length;

    return t("organisations.showing", {
      count,
      number: formatNumber(count),
      shown: formatNumber(this.organisations.length),
    });
  }

  @action
  choose(id) {
    this.chosen = id;
    this.a11y.announce(this.#count);
  }

  @action
  type(event) {
    this.search = event.target.value;
    discourseDebounce(this, this.announceCount, INPUT_DELAY);
  }

  announceCount() {
    this.a11y.announce(this.#count);
  }

  <template>
    <div class="apim-organisation-list">
      <DFilterInput
        aria-label={{t "organisations.search"}}
        placeholder={{t "organisations.search"}}
        @filterAction={{this.type}}
        @icons={{hash left="magnifying-glass"}}
        @value={{this.search}}
      />
      <ApimFilters @filters={{this.filters}} @onChoose={{this.choose}} />
      {{#if this.showing}}
        <p class="apim-note apim-organisation-list__showing">
          {{this.showing}}
        </p>
      {{/if}}
    </div>

    {{#if this.organisations}}
      {{yield this.organisations}}
    {{else}}
      <p class="apim-note">{{t "organisations.no_matches"}}</p>
    {{/if}}
  </template>
}
