import Component from "@glimmer/component";
import { formatMonth, formatNumber, t } from "../../lib/apim.js";

const HEIGHT = 24;
const BAR = 6;
const GAP = 2;

// Calls in each month, small enough to go in a table. The last month isn't over yet, so it's
// paler than the rest.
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

  get finished() {
    return this.bars.slice(0, -1).join("");
  }

  get soFar() {
    return this.bars.at(-1);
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
        <path class="apim-month-bars__so-far" d={{this.soFar}} />
      </svg>
    {{/if}}
  </template>
}
