import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import { focusAfterRender, formatNumber, t } from "../../lib/apim.js";

const MOST = 5;

const calls = ({ calls: count }) =>
  t("problems.calls", { count, number: formatNumber(count) });
const nameOf = ({ endpoint }) => endpoint ?? t("endpoints.unknown");

// What a key has been used for, with the busiest first
export default class ApimEndpoints extends Component {
  @tracked showAll = false;

  get shown() {
    const { endpoints } = this.args;
    return this.showAll ? endpoints : endpoints.slice(0, MOST);
  }

  get moreLabel() {
    const count = this.args.endpoints.length - MOST;
    return count > 0 && !this.showAll
      ? t("problems.show_more", { count })
      : null;
  }

  @action
  more() {
    this.showAll = true;
    focusAfterRender(`#${this.args.id} li:nth-child(${MOST + 1})`);
  }

  <template>
    {{#if @endpoints}}
      <div class="apim-problems">
        {{yield}}
        <ul class="apim-list apim-problems__list" id={{@id}}>
          {{#each this.shown as |row|}}
            <li class="apim-list__row apim-problems__problem" tabindex="-1">
              <span class="apim-problems__where">
                {{#if (and row.path row.endpoint)}}
                  <a href={{getURL row.path}}>{{row.endpoint}}</a>
                {{else}}
                  {{nameOf row}}
                {{/if}}
                <span class="apim-note">{{row.api}}</span>
              </span>
              <span class="apim-problems__calls">{{calls row}}</span>
            </li>
          {{/each}}
        </ul>
        {{#if this.moreLabel}}
          <DButton
            class="btn-default btn-small"
            @action={{this.more}}
            @translatedLabel={{this.moreLabel}}
          />
        {{/if}}
      </div>
    {{/if}}
  </template>
}
