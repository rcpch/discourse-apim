import Component from "@glimmer/component";
import { trustHTML } from "@ember/template";
import { t } from "../../lib/apim.js";

export default class ApimMeter extends Component {
  get tone() {
    const { enforced, used, limit } = this.args.allowance;

    if (!enforced) {
      return "guide";
    }

    return used >= limit ? "full" : used >= limit * 0.75 ? "nearly" : "fine";
  }

  get value() {
    const { used, limit } = this.args.allowance;
    return Math.min(used, limit);
  }

  get width() {
    return trustHTML(
      `width: ${(this.value * 100) / this.args.allowance.limit}%`
    );
  }

  <template>
    <div
      aria-label={{t "allowance.label"}}
      aria-valuemax={{@allowance.limit}}
      aria-valuemin="0"
      aria-valuenow={{this.value}}
      aria-valuetext={{@text}}
      class="apim-meter --{{this.tone}}"
      role="meter"
    >
      <div class="apim-meter__used" style={{this.width}}></div>
    </div>
  </template>
}
