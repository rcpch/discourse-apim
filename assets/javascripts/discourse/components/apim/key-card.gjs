import Component from "@glimmer/component";
import {
  ago,
  explainApiProblem,
  explainStatus,
  formatDate,
  t,
} from "../../lib/apim.js";
import ApimAllowance from "./allowance.gjs";
import ApimAskForHelp from "./ask-for-help.gjs";
import ApimFirstCall from "./first-call.gjs";
import ApimKeyAbout from "./key-about.gjs";
import ApimKeyAccess from "./key-access.gjs";
import ApimPlanRequest from "./plan-request.gjs";
import ApimStatus from "./status.gjs";
import ApimStillNeeded from "./still-needed.gjs";
import ApimUsage from "./usage.gjs";

const WITH_ADVICE = [
  "limit_reached",
  "near_limit",
  "failing",
  "gone_quiet",
  "never_used",
  "suspended",
];

// They haven't said that they still need it, or have said that they don't
const ASKED_IF_NEEDED = ["waiting", "overdue", "turned_off"];

export default class ApimKeyCard extends Component {
  // Stays once they've finished, so they can see that it worked
  firstCall = this.args.apiKey.first_call;

  // If it needs replacing, that's what they've come to do. It stays there once they have, so
  // that nothing moves.
  accessFirst = Boolean(this.args.apiKey.leaked || this.args.apiKey.notice);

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

  get askedIfNeeded() {
    return ASKED_IF_NEEDED.includes(this.args.apiKey.idle_check?.state);
  }

  get suspended() {
    const { active, notice } = this.args.apiKey;
    return notice && !active
      ? t("notice.suspended", { date: formatDate(notice.created_at) })
      : null;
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

      {{#if this.askedIfNeeded}}
        <ApimStillNeeded
          @apiKey={{@apiKey}}
          @onReload={{@onReload}}
          @owner={{@owner}}
        />
      {{else if this.suspended}}
        <div class="apim-advice apim-key-notice" data-notice="suspended">
          <p>{{this.suspended}}</p>
          <p class="apim-quote">{{@apiKey.notice.reason}}</p>
          <p>{{t "notice.if_wrong"}}</p>
        </div>
      {{else if this.advice}}
        <p
          class="apim-advice {{if @apiKey.needs_attention '--needs-attention'}}"
        >{{this.advice}}</p>
      {{/if}}

      {{#let
        (component ApimKeyAccess apiKey=@apiKey onReload=@onReload owner=@owner)
        as |KeyAccess|
      }}
        {{#if (and @apiKey.active this.accessFirst)}}
          <KeyAccess />
        {{/if}}

        <ApimKeyAbout
          @apiKey={{@apiKey}}
          @canManage={{@owner.can_manage}}
          @hideQuestion={{this.askedIfNeeded}}
        />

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

        {{#if (and @apiKey.active (not this.accessFirst))}}
          <KeyAccess />
        {{/if}}
      {{/let}}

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
