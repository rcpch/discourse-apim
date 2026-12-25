import Component from "@glimmer/component";
import getURL from "discourse/lib/get-url";
import {
  ago,
  explainApiProblem,
  explainLeak,
  explainStatus,
  formatDate,
  t,
} from "../../lib/apim.js";
import ApimAllowance from "./allowance.gjs";
import ApimAskForHelp from "./ask-for-help.gjs";
import ApimConnection from "./connection.gjs";
import ApimFirstCall from "./first-call.gjs";
import ApimKeyAbout from "./key-about.gjs";
import ApimKeySecret from "./key-secret.gjs";
import ApimPlanRequest from "./plan-request.gjs";
import { describeLimits } from "./plans.gjs";
import ApimStatus from "./status.gjs";
import ApimUsage from "./usage.gjs";

const WITH_ADVICE = [
  "limit_reached",
  "near_limit",
  "failing",
  "gone_quiet",
  "never_used",
  "suspended",
];

export default class ApimKeyCard extends Component {
  // Stays once they've finished, so they can see that it worked
  firstCall = this.args.apiKey.first_call;

  get headingId() {
    return `apim-key-${this.args.apiKey.id}`;
  }

  get lastCall() {
    const { last_called_at, known_from } = this.args.apiKey;

    if (last_called_at) {
      return t("last_call", { ago: ago(last_called_at) });
    }

    // It might be older than Azure's figures
    return known_from
      ? t("no_calls_since", {
          date: formatDate(known_from, { year: "numeric" }),
        })
      : t("no_calls_yet");
  }

  get advice() {
    const { apiKey } = this.args;
    // Checking their own system wouldn't help
    const notTheirs =
      apiKey.status === "failing" &&
      apiKey.api_problems.some(({ to_blame }) => to_blame);

    return WITH_ADVICE.includes(apiKey.status) &&
      !apiKey.first_call &&
      !notTheirs
      ? explainStatus("advice", apiKey)
      : null;
  }

  get leaked() {
    return explainLeak("key", this.args.apiKey);
  }

  get private() {
    return t("key.private", { name: this.args.owner.title });
  }

  get reference() {
    return t("key.reference", { reference: this.args.apiKey.reference });
  }

  <template>
    <section
      aria-labelledby={{this.headingId}}
      class="apim-key"
      data-key-id={{@apiKey.id}}
    >
      <header class="apim-key__header">
        <div>
          <h3 id={{this.headingId}} tabindex="-1">{{@apiKey.name}}</h3>
          {{#if @usageKnown}}
            <p class="apim-note">{{this.lastCall}}</p>
          {{/if}}
        </div>
        <ApimStatus @status={{@apiKey.status}} />
      </header>

      {{#each @apiKey.api_problems as |problem|}}
        <p
          class="apim-advice
            {{if (eq problem.kind 'failing') '--needs-attention'}}"
          data-api-problem={{problem.kind}}
        >{{explainApiProblem problem}}</p>
      {{/each}}

      {{#if this.advice}}
        <p
          class="apim-advice {{if @apiKey.needs_attention '--needs-attention'}}"
        >{{this.advice}}</p>
      {{/if}}

      <ApimKeyAbout @apiKey={{@apiKey}} @canManage={{@owner.can_manage}} />

      {{#if @apiKey.allowance}}
        <ApimAllowance
          @allowance={{@apiKey.allowance}}
          @knownFrom={{@apiKey.known_from}}
        />
      {{/if}}

      <ApimPlanRequest
        @apiKey={{@apiKey}}
        @canManage={{@owner.can_manage}}
        @onChange={{@onReload}}
      />

      {{#if @apiKey.active}}
        <div class="apim-key__secret">
          {{#if this.leaked}}
            <p
              class="apim-advice {{if @apiKey.leaked.seen '--needs-attention'}}"
            >{{this.leaked}}</p>
          {{/if}}
          {{#if @apiKey.can_reveal}}
            <ApimKeySecret
              @apiKey={{@apiKey}}
              @canManage={{@owner.can_manage}}
              @onReplace={{@onReload}}
            />
          {{else}}
            <p class="apim-note">{{this.private}}</p>
          {{/if}}

          {{#if @apiKey.apis}}
            <details class="apim-more">
              <summary>{{t "connect.title"}}</summary>
              {{#each @apiKey.apis as |api|}}
                <h4><a href={{getURL api.path}}>{{api.name}}</a></h4>
                <ApimConnection @api={{api}} />
              {{/each}}
              {{#each (describeLimits @apiKey) as |limit|}}
                <p class="apim-note">{{limit}}</p>
              {{/each}}
              <p class="apim-note">{{this.reference}}</p>
            </details>
          {{/if}}
        </div>
      {{/if}}

      {{#if this.firstCall}}
        <ApimFirstCall
          @apiKey={{@apiKey}}
          @example={{this.firstCall}}
          @onArrive={{@onReload}}
        />
      {{/if}}

      {{#if @usageKnown}}
        <ApimUsage
          @days={{@apiKey.days}}
          @endpoints={{@apiKey.endpoints}}
          @problems={{@apiKey.problems}}
          @problemsKnownFrom={{@apiKey.problems_known_from}}
          @usageKey={{@apiKey}}
          @years={{@apiKey.years}}
        />
      {{/if}}

      <ApimAskForHelp
        @apiKey={{@apiKey}}
        @helpGroup={{@helpGroup}}
        @owner={{@owner}}
        @usageKnown={{@usageKnown}}
      />
    </section>
  </template>
}
