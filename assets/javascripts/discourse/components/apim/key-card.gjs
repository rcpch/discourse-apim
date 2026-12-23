import Component from "@glimmer/component";
import { ago, explainStatus, formatDate, t } from "../../lib/apim.js";
import ApimAllowance from "./allowance.gjs";
import ApimKeySecret from "./key-secret.gjs";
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
  get headingId() {
    return `apim-key-${this.args.apiKey.id}`;
  }

  get lastCall() {
    const { last_called_at, known_from } = this.args.apiKey;

    if (last_called_at) {
      return t("last_call", { ago: ago(last_called_at) });
    }

    // It might be older than Azure's logs
    return known_from
      ? t("no_calls_since", {
          date: formatDate(known_from, { year: "numeric" }),
        })
      : t("no_calls_yet");
  }

  get advice() {
    const { apiKey } = this.args;
    return WITH_ADVICE.includes(apiKey.status)
      ? explainStatus("advice", apiKey)
      : null;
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

      {{#if this.advice}}
        <p
          class="apim-advice {{if @apiKey.needs_attention '--needs-attention'}}"
        >{{this.advice}}</p>
      {{/if}}

      {{#if @apiKey.allowance}}
        <ApimAllowance
          @allowance={{@apiKey.allowance}}
          @knownFrom={{@apiKey.known_from}}
        />
      {{/if}}

      {{#if @apiKey.active}}
        <div class="apim-key__secret">
          {{#if @apiKey.can_reveal}}
            <ApimKeySecret
              @apiKey={{@apiKey}}
              @canManage={{@owner.can_manage}}
            />
          {{else}}
            <p class="apim-note">{{this.private}}</p>
          {{/if}}

          {{#if @apiKey.apis}}
            <details class="apim-connect">
              <summary>{{t "connect.title"}}</summary>
              {{#each @apiKey.apis as |api|}}
                <dl>
                  <dt>{{api.name}}</dt>
                  <dd>
                    <span>{{t "connect.address"}}</span>
                    <code>{{api.base_url}}</code>
                    {{#if api.version_query}}
                      <span>{{t "connect.version_query"}}</span>
                      <code>?{{api.version_query}}</code>
                    {{/if}}
                    {{#if api.key_header}}
                      <span>{{t "connect.header"}}</span>
                      <code>{{api.key_header}}</code>
                    {{/if}}
                    {{#if api.version_header}}
                      <span>{{t "connect.version_header"}}</span>
                      <code>{{api.version_header}}</code>
                    {{/if}}
                  </dd>
                </dl>
              {{/each}}
              {{#each (describeLimits @apiKey) as |limit|}}
                <p class="apim-note">{{limit}}</p>
              {{/each}}
              <p class="apim-note">{{this.reference}}</p>
            </details>
          {{/if}}
        </div>
      {{/if}}

      {{#if @usageKnown}}
        <ApimUsage
          @days={{@apiKey.days}}
          @problems={{@apiKey.problems}}
          @problemsKnownFrom={{@apiKey.problems_known_from}}
          @usageKey={{@apiKey}}
        />
      {{/if}}
    </section>
  </template>
}
