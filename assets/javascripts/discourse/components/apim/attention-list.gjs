import Component from "@glimmer/component";
import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { explainStatus, t } from "../../lib/apim.js";
import ApimStatus from "./status.gjs";

// Worst first
const ORDER = ["limit_reached", "gone_quiet", "failing", "near_limit"];

const reasonFor = (key) => explainStatus("dashboard.reasons", key);

export default class ApimAttentionList extends Component {
  get keys() {
    return this.args.keys
      .filter((key) => key.needs_attention)
      .sort(
        (a, b) =>
          ORDER.indexOf(a.status) - ORDER.indexOf(b.status) || b.calls - a.calls
      );
  }

  <template>
    <section class="apim-attention">
      <h2>{{t "dashboard.attention"}}</h2>
      {{#if this.keys}}
        <ul>
          {{#each this.keys key="id" as |key|}}
            <li>
              <div>
                <button
                  class="apim-link"
                  type="button"
                  {{on "click" (fn @onOpen key)}}
                >{{key.customer}}</button>
                <span class="apim-table__about">{{key.name}}</span>
              </div>
              <ApimStatus @status={{key.status}} />
              <span class="apim-attention__reason">{{reasonFor key}}</span>
            </li>
          {{/each}}
        </ul>
      {{else}}
        <p class="apim-note">{{t "dashboard.attention_none"}}</p>
      {{/if}}
    </section>
  </template>
}
