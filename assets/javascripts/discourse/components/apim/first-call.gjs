import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { ago, t } from "../../lib/apim.js";
import ApimRequest from "./request.gjs";

const Step = <template>
  <li class="apim-first-call__step {{if @done '--done'}}">
    {{dIcon (if @done "circle-check" "far-circle")}}
    <div class="apim-first-call__about">
      <p>
        {{@title}}
        {{#if @done}}
          <span class="sr-only">{{t "first_call.done"}}</span>
        {{/if}}
      </p>
      {{yield}}
    </div>
  </li>
</template>;

// What to do with a new key, ticked off as it happens
export default class ApimFirstCall extends Component {
  @service messageBus;

  @tracked sentHere = false;

  constructor() {
    super(...arguments);
    this.messageBus.subscribe(
      this.channel,
      this.args.onArrive,
      this.args.example.message_bus_last_id
    );
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.messageBus.unsubscribe(this.channel, this.args.onArrive);
  }

  get channel() {
    return `/apim/keys/${this.args.apiKey.id}`;
  }

  get arrived() {
    const { last_called_at } = this.args.apiKey;
    return last_called_at
      ? t("first_call.arrived", { ago: ago(last_called_at) })
      : null;
  }

  @action
  tickSent() {
    this.sentHere = true;
  }

  <template>
    <div class="apim-first-call">
      <h4>{{t "first_call.title"}}</h4>
      <ol class="apim-first-call__steps">
        <Step @done={{true}} @title={{t "first_call.get_key"}} />
        <Step
          @done={{or this.sentHere this.arrived}}
          @title={{t "first_call.send"}}
        >
          <ApimRequest
            @api={{@example.api}}
            @endpoint={{@example.endpoint}}
            @idSuffix={{@apiKey.id}}
            @keys={{array @apiKey}}
            @onSent={{this.tickSent}}
          />
        </Step>
        <Step
          @done={{this.arrived}}
          @title={{or this.arrived (t "first_call.arrive")}}
        >
          {{#unless this.arrived}}
            <p class="apim-note">{{t "first_call.wait"}}</p>
          {{/unless}}
        </Step>
      </ol>
    </div>
  </template>
}
