import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DButton from "discourse/ui-kit/d-button";
import { t } from "../../lib/apim.js";
import { describeKey } from "../../lib/help.js";

// Starts a message to the team, about a key or about getting one
export default class ApimAskForHelp extends Component {
  @service composer;

  get label() {
    return `discourse_apim.help.${this.args.apiKey ? "ask" : "ask_for_key"}`;
  }

  @action
  ask() {
    const { apiKey, owner, helpGroup, usageKnown } = this.args;

    this.composer.openNewMessage({
      recipients: helpGroup,
      hasGroups: true,
      title: apiKey
        ? t("help.title", { name: apiKey.name })
        : t("help.title_new", { name: owner.title }),
      body: apiKey
        ? describeKey(apiKey, { owner, usageKnown })
        : `**${t("help.purpose")}**\n\n`,
    });
  }

  <template>
    {{#if @helpGroup}}
      <div>
        <DButton
          class="btn-default apim-ask"
          @action={{this.ask}}
          @icon="circle-question"
          @label={{this.label}}
        />
      </div>
    {{/if}}
  </template>
}
