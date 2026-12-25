import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import { focusAfterRender, formatDate, t } from "../../lib/apim.js";

// Asks whoever has a key that nobody's using if they still need it. If it's been turned off
// because of that, they can turn it back on.
export default class ApimStillNeeded extends Component {
  @service toasts;

  @tracked answering = null;

  get isOff() {
    return this.args.apiKey.idle_check.state === "turned_off";
  }

  get about() {
    const { idle_check, notice } = this.args.apiKey;

    return t(`still_needed.${idle_check.state}`, {
      date: formatDate(this.isOff ? notice.created_at : idle_check.due_on),
    });
  }

  // An admin can look at somebody else's page, which isn't a group's
  get ownersOnly() {
    const { can_manage, is_group } = this.args.owner;
    return is_group && !can_manage;
  }

  @action
  keep() {
    return this.answer(true, this.isOff ? "now_on" : "kept");
  }

  @action
  turnOff() {
    return this.answer(false, "now_off");
  }

  async answer(needed, done) {
    const { apiKey, onReload } = this.args;
    this.answering = done;

    try {
      await ajax(`/apim/keys/${apiKey.id}/idle-check.json`, {
        type: "PUT",
        data: { needed },
      });
      await onReload();
      this.toasts.success({
        duration: "long",
        data: { message: t(`still_needed.${done}`) },
      });
      focusAfterRender(`#apim-key-${apiKey.id}`);
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.answering = null;
    }
  }

  <template>
    <div
      class="apim-advice apim-still-needed"
      data-state={{@apiKey.idle_check.state}}
    >
      <p>{{this.about}}</p>

      {{#if this.isOff}}
        <p class="apim-quote">{{@apiKey.notice.reason}}</p>
        {{#if this.ownersOnly}}
          <p>{{t "still_needed.turn_on_owners_only"}}</p>
        {{else}}
          <p>{{t "still_needed.turn_on_about"}}</p>
        {{/if}}
      {{else}}
        <p>{{t "still_needed.why"}}</p>
        {{#if this.ownersOnly}}
          <p>{{t "still_needed.owners_only"}}</p>
        {{/if}}
      {{/if}}

      {{#if @owner.can_manage}}
        <div class="apim-actions">
          {{#if this.isOff}}
            <DButton
              class="btn-primary btn-small"
              @action={{this.keep}}
              @isLoading={{this.answering}}
              @label="discourse_apim.still_needed.turn_on"
            />
          {{else}}
            <DButton
              class="btn-primary btn-small"
              @action={{this.keep}}
              @isLoading={{eq this.answering "kept"}}
              @label="discourse_apim.still_needed.keep"
            />
            <DButton
              class="btn-default btn-small"
              @action={{this.turnOff}}
              @isLoading={{eq this.answering "now_off"}}
              @label="discourse_apim.still_needed.turn_off"
            />
          {{/if}}
        </div>
      {{/if}}
    </div>
  </template>
}
