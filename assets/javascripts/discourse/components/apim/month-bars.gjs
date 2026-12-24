import Component from "@glimmer/component";
import { formatMonth, formatNumber, t } from "../../lib/apim.js";

const HEIGHT = 24;
const BAR = 6;
const GAP = 2;

// Calls in each month, small enough to go in a table. This month isn't over yet, so it's paler
// than the rest.
export default class ApimMonthBars extends Component {
  get most() {
    return Math.max(...this.args.calls);
  }

  get viewBox() {
    return `0 0 ${this.args.calls.length * (BAR + GAP) - GAP} ${HEIGHT}`;
  }

  get bars() {
    return this.args.calls.map((calls, index) => {
      // Tall enough to see, if there were any
      const height = calls ? Math.max((calls * HEIGHT) / this.most, 1) : 0;
      return `M${index * (BAR + GAP)} ${HEIGHT}v${-height}h${BAR}v${height}z`;
    });
  }

  get thisMonth() {
    const month = moment.utc().format("YYYY-MM");
    return this.args.months.findIndex((date) => date.startsWith(month));
  }

  get finished() {
    return this.bars.filter((_, index) => index !== this.thisMonth).join("");
  }

  get soFar() {
    return this.bars[this.thisMonth];
  }

  get description() {
    const busiest = this.args.calls.indexOf(this.most);

    return t("health.chart", {
      month: formatMonth(this.args.months[busiest], { year: "numeric" }),
      calls: formatNumber(this.most),
    });
  }

  <template>
    {{#if this.most}}
      <svg
        aria-label={{this.description}}
        class="apim-month-bars"
        preserveAspectRatio="none"
        role="img"
        viewBox={{this.viewBox}}
      >
        <title>{{this.description}}</title>
        <path d={{this.finished}} />
        {{#if this.soFar}}
          <path class="apim-month-bars__so-far" d={{this.soFar}} />
        {{/if}}
      </svg>
    {{/if}}
  </template>
}
