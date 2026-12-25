import Component from "@glimmer/component";
import { t } from "../../lib/apim.js";

const HEIGHT = 30;
const BAR = 2;
const GAP = 1;
// Enough to see, if there were any calls
const SHORTEST = 2;
// A bar this many times as slow as usual, or that took a second, is as tall as they get
const TIMES_USUAL = 3;
const SECOND = 1000;

// How long calls took on each day, small enough to go in a table. Days with a problem are red.
export default class ApimDayBars extends Component {
  get viewBox() {
    return `0 0 ${this.args.days.length * (BAR + GAP) - GAP} ${HEIGHT}`;
  }

  get normal() {
    return this.path((day) => !day.problem);
  }

  get bad() {
    return this.path((day) => day.problem);
  }

  get description() {
    const count = this.args.days.filter((day) => day?.problem).length;
    return count
      ? t("api_health.chart", { count })
      : t("api_health.chart_no_problems");
  }

  height({ average_ms, problem }) {
    if (problem === "failing") {
      return HEIGHT;
    }

    const tallest = Math.max(this.args.usual * TIMES_USUAL, SECOND);
    const height = Math.round((average_ms * HEIGHT) / tallest);
    return Math.min(Math.max(height, SHORTEST), HEIGHT);
  }

  path(matches) {
    return this.args.days
      .map((day, index) => {
        if (!day || !matches(day)) {
          return "";
        }

        const height = this.height(day);
        return `M${index * (BAR + GAP)} ${HEIGHT}v${-height}h${BAR}v${height}z`;
      })
      .join("");
  }

  <template>
    <svg
      aria-label={{this.description}}
      class="apim-day-bars"
      preserveAspectRatio="none"
      role="img"
      viewBox={{this.viewBox}}
    >
      <title>{{this.description}}</title>
      <path d={{this.normal}} />
      <path class="apim-day-bars__bad" d={{this.bad}} />
    </svg>
  </template>
}
