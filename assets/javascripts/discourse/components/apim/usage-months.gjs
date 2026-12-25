import Component from "@glimmer/component";
import { action } from "@ember/object";
import { LinkTo } from "@ember/routing";
import { trustHTML } from "@ember/template";
import { focusAfterRender, formatNumber, t } from "../../lib/apim.js";

// It might be too soon to tell
const numberOrDash = (value) => (value === null ? "–" : formatNumber(value));

// How everyone did in each month of a year. Each opens that month.
export default class ApimUsageMonths extends Component {
  // Opening a month takes this away
  willDestroy() {
    super.willDestroy(...arguments);
    focusAfterRender("#apim-usage-title", { onlyIfLost: true });
  }

  @action
  barWidth({ calls }) {
    const most = Math.max(...this.args.months.map((month) => month.calls), 1);
    return trustHTML(`width: ${(calls * 100) / most}%`);
  }

  <template>
    <table class="apim-usage-months">
      <thead>
        <tr>
          <th scope="col">{{t "usage_report.month"}}</th>
          <th class="apim-usage-months__number" colspan="2" scope="col">
            {{t "usage_report.calls"}}
          </th>
          <th class="apim-usage-months__number" scope="col">
            {{t "usage_report.organisations"}}
          </th>
          <th class="apim-usage-months__number" scope="col">{{t
              "usage_report.started"
            }}</th>
          <th class="apim-usage-months__number" scope="col">{{t
              "usage_report.stopped"
            }}</th>
        </tr>
      </thead>
      <tbody>
        {{#each @months key="id" as |month|}}
          <tr data-month={{month.id}}>
            <th scope="row">
              <LinkTo @query={{hash period=month.id}} @route="apim-usage">
                {{~month.name~}}
              </LinkTo>
            </th>
            <td class="apim-usage-months__bar-cell">
              <div
                class="apim-usage-months__bar"
                style={{this.barWidth month}}
              ></div>
            </td>
            <td class="apim-usage-months__number">{{formatNumber
                month.calls
              }}</td>
            <td class="apim-usage-months__number">{{formatNumber
                month.organisations
              }}</td>
            <td class="apim-usage-months__number">{{numberOrDash
                month.started
              }}</td>
            <td class="apim-usage-months__number">{{numberOrDash
                month.stopped
              }}</td>
          </tr>
        {{/each}}
      </tbody>
    </table>
  </template>
}
