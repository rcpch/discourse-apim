import Component from "@glimmer/component";
import { formatDate, formatNumber, formatReset, t } from "../../lib/apim.js";
import ApimMeter from "./meter.gjs";

export default class ApimAllowance extends Component {
  get text() {
    const { used, limit, enforced } = this.args.allowance;

    return t(enforced ? "allowance.used" : "allowance.used_guide", {
      used: formatNumber(used),
      limit: formatNumber(limit),
    });
  }

  get resets() {
    return t("allowance.resets", {
      date: formatReset(this.args.allowance),
    });
  }

  get note() {
    const { used, limit, enforced, runs_out_at } = this.args.allowance;

    if (!enforced) {
      return t(
        used > limit && !this.args.forStaff
          ? "allowance.over_guide_note"
          : "allowance.guide_note"
      );
    }

    if (runs_out_at) {
      return t("allowance.runs_out", { date: formatDate(runs_out_at) });
    }

    return t("allowance.note");
  }

  // Azure's figures might not go back to when this period started, or the key could have been
  // on another plan for some of it
  get startNote() {
    const { starts_at, counts_from } = this.args.allowance;
    const [from] = [this.args.knownFrom, counts_from.slice(0, 10)]
      .filter(Boolean)
      .sort()
      .reverse();

    return from > starts_at.slice(0, 10)
      ? t("allowance.known_from", { date: formatDate(from) })
      : null;
  }

  <template>
    <div class="apim-allowance">
      <div class="apim-allowance__text">
        <strong>{{this.text}}</strong>
        <span>{{this.resets}}</span>
      </div>
      <ApimMeter @allowance={{@allowance}} @text={{this.text}} />
      <p class="apim-note">{{this.note}} {{this.startNote}}</p>
    </div>
  </template>
}
