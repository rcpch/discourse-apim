import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import { confirmedRequest, focusAfterRender, t } from "../../lib/apim.js";
import ApimSecretField from "./secret-field.gjs";

export default class ApimKeySecret extends Component {
  @service dialog;
  @service toasts;

  @tracked secrets = null;
  @tracked loading = false;
  @tracked replacing = Boolean(this.args.apiKey.replacing_since);

  get path() {
    return `/apim/keys/${this.args.apiKey.id}`;
  }

  get replacingId() {
    return `apim-replacing-${this.args.apiKey.id}`;
  }

  get showButton() {
    return `[data-key-id="${this.args.apiKey.id}"] .apim-show-key`;
  }

  // It's what they've come to do, if your team has asked them to or someone could have the key
  get replaceClass() {
    const { leaked, notice } = this.args.apiKey;
    return leaked?.seen || notice?.kind === "replacement_due"
      ? "btn-primary"
      : "btn-flat";
  }

  get showIcon() {
    return this.secrets ? "far-eye-slash" : "far-eye";
  }

  get showLabel() {
    const wording = this.replacing ? "replace" : "key";
    return `discourse_apim.${wording}.${this.secrets ? "hide" : "show"}`;
  }

  async request(endpoint, type) {
    this.loading = true;

    try {
      return await confirmedRequest(
        this.dialog,
        `${this.path}/${endpoint}.json`,
        type
      );
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.loading = false;
    }
  }

  @action
  async toggle() {
    this.secrets = this.secrets
      ? null
      : ((await this.request("reveal", "POST")) ?? null);
    focusAfterRender(this.showButton, { onlyIfLost: true });
  }

  @action
  startReplacing() {
    this.dialog.confirm({
      title: t("replace.confirm_title"),
      message: t("replace.confirm_message"),
      confirmButtonLabel: "discourse_apim.replace.confirm_button",
      didConfirm: async () => {
        const secrets = await this.request("replacement", "POST");

        if (secrets) {
          this.secrets = secrets;
          this.replacing = true;
          focusAfterRender(`#${this.replacingId}`);
        }
      },
    });
  }

  stopReplacing() {
    this.secrets = null;
    this.replacing = false;
    focusAfterRender(this.showButton);
  }

  @action
  finishReplacing() {
    this.dialog.deleteConfirm({
      title: t("replace.finish_title"),
      message: t("replace.finish_message"),
      confirmButtonLabel: "discourse_apim.replace.finish",
      didConfirm: async () => {
        if (await this.request("replacement", "PUT")) {
          this.stopReplacing();
          this.toasts.success({
            duration: "long",
            data: { message: t("replace.finished") },
          });
          this.args.onReplace();
        }
      },
    });
  }

  @action
  async cancelReplacing() {
    try {
      await ajax(`${this.path}/replacement.json`, { type: "DELETE" });
      this.stopReplacing();
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    {{#if this.replacing}}
      <div class="apim-replacing">
        <h4 id={{this.replacingId}} tabindex="-1">{{t "replace.title"}}</h4>
        <ol class="apim-replacing__steps">
          <li>{{t "replace.step_1"}}</li>
          <li>{{t "replace.step_2"}}</li>
          <li>{{t "replace.step_3"}} {{t "replace.both_work"}}</li>
        </ol>
        <ApimSecretField
          @label={{t "replace.new_key"}}
          @value={{this.secrets.replacement}}
        />
        <ApimSecretField
          @label={{t "replace.old_key"}}
          @value={{this.secrets.current}}
        />
        <div class="apim-actions">
          <DButton
            class="{{if this.secrets 'btn-default' 'btn-primary'}}
              apim-show-key"
            @action={{this.toggle}}
            @icon={{this.showIcon}}
            @isLoading={{this.loading}}
            @label={{this.showLabel}}
          />
          {{#if @canManage}}
            <DButton
              class="btn-danger apim-finish-replacing"
              @action={{this.finishReplacing}}
              @label="discourse_apim.replace.finish"
            />
            <DButton
              class="btn-flat"
              @action={{this.cancelReplacing}}
              @label="discourse_apim.replace.cancel"
            />
          {{/if}}
        </div>
      </div>
    {{else}}
      <div class="apim-secret-row">
        <ApimSecretField
          @label={{t "key.title"}}
          @value={{this.secrets.current}}
        />
        <div class="apim-actions">
          <DButton
            class="btn-default apim-show-key"
            @action={{this.toggle}}
            @icon={{this.showIcon}}
            @isLoading={{this.loading}}
            @label={{this.showLabel}}
          />
          {{#if @canManage}}
            <DButton
              class="{{this.replaceClass}} apim-replace-key"
              @action={{this.startReplacing}}
              @icon="rotate"
              @label="discourse_apim.replace.start"
            />
          {{/if}}
        </div>
      </div>
    {{/if}}
  </template>
}
