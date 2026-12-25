import Component from "@glimmer/component";
import { formatMonth, formatNumber, t } from "../../lib/apim.js";

// Successful calls with one key in each month, with a column for each year to compare them
export default class ApimYears extends Component {
  get months() {
    const { years } = this.args;
    const [latest] = years;

    return latest.months.map((_, index) => {
      const starts = moment.utc(latest.starts_on).add(index, "months");

      return {
        name: formatMonth(starts),
        years: years.map(({ months }) => ({
          calls: months[index],
          known: months[index] !== null,
          soFar: months === latest.months && starts.isSame(moment(), "month"),
        })),
      };
    });
  }

  <template>
    {{#if @years}}
      <details class="apim-more">
        <summary class="apim-more__summary">{{t "years.title"}}</summary>
        <p class="apim-note">{{t "years.about"}}</p>
        <div class="apim-years">
          <table>
            <thead>
              <tr>
                <th scope="col">{{t "years.month"}}</th>
                {{#each @years as |year|}}
                  <th class="apim-years__number" scope="col">{{year.name}}</th>
                {{/each}}
              </tr>
            </thead>
            <tbody>
              {{#each this.months as |month|}}
                <tr>
                  <th scope="row">{{month.name}}</th>
                  {{#each month.years as |year|}}
                    <td class="apim-years__number">
                      {{#if year.known}}
                        {{formatNumber year.calls}}
                        {{#if year.soFar}}
                          <p class="apim-note">{{t "years.so_far"}}</p>
                        {{/if}}
                      {{/if}}
                    </td>
                  {{/each}}
                </tr>
              {{/each}}
            </tbody>
            <tfoot>
              <tr>
                <th scope="row">{{t "years.total"}}</th>
                {{#each @years as |year|}}
                  <td class="apim-years__number">{{formatNumber
                      year.calls
                    }}</td>
                {{/each}}
              </tr>
            </tfoot>
          </table>
        </div>
      </details>
    {{/if}}
  </template>
}
