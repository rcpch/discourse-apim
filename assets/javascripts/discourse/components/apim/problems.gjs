import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import {
  ago,
  focusAfterRender,
  formatDate,
  formatNumber,
  joinList,
  t,
} from "../../lib/apim.js";

const MOST = 5;

const calls = ({ calls: count }) =>
  t("problems.calls", { count, number: formatNumber(count) });
const keys = ({ keys: count }) =>
  t("problems.keys", { count, number: formatNumber(count) });
const last = (problem) => t("problems.last", { ago: ago(problem.last_at) });

// Why calls went wrong, and what to do about it
export default class ApimProblems extends Component {
  @tracked showAll = false;

  get shown() {
    const { problems } = this.args;
    return this.showAll ? problems : problems.slice(0, MOST);
  }

  get moreLabel() {
    const count = this.args.problems.length - MOST;
    return count > 0 && !this.showAll
      ? t("problems.show_more", { count })
      : null;
  }

  get startNote() {
    const { knownFrom } = this.args;
    return knownFrom
      ? t("problems.known_from", {
          date: formatDate(knownFrom, { year: "numeric" }),
        })
      : null;
  }

  @action
  more() {
    this.showAll = true;
    focusAfterRender(`#${this.args.id} li:nth-child(${MOST + 1})`);
  }

  <template>
    {{#if @problems}}
      <div class="apim-problems">
        {{yield}}
        <ul class="apim-list apim-problems__list" id={{@id}}>
          {{#each this.shown as |problem|}}
            <li class="apim-list__row apim-problems__problem" tabindex="-1">
              <span class="apim-problems__title">
                {{problem.title}}
                {{#if problem.code}}
                  <span class="apim-problems__code">{{problem.code}}</span>
                {{/if}}
              </span>
              <span class="apim-problems__calls">{{calls problem}}</span>
              <span class="apim-problems__where">
                {{#if problem.path}}
                  <a href={{getURL problem.path}}>{{if
                      problem.endpoint
                      problem.endpoint
                      problem.api
                    }}</a>
                {{else}}
                  {{problem.endpoint}}
                {{/if}}
                {{#if problem.endpoint}}
                  <span class="apim-note">{{problem.api}}</span>
                {{/if}}
              </span>
              <span class="apim-problems__when apim-note">
                {{joinList (if @forStaff (keys problem)) (last problem)}}
              </span>
              {{#unless @forStaff}}
                <p class="apim-problems__advice">{{problem.advice}}</p>
              {{/unless}}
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
        {{#if this.startNote}}
          <p class="apim-note">{{this.startNote}}</p>
        {{/if}}
      </div>
    {{/if}}
  </template>
}
