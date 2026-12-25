import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { extractError, popupAjaxError } from "discourse/lib/ajax-error";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import {
  describeInvited,
  focusAfterRender,
  joinSentences,
  t,
} from "../../lib/apim.js";

// For a key that only your team can see, to get it to the customer it's for
export default class ApimOwnerInvite extends Component {
  @service currentUser;
  @service siteSettings;

  @tracked draft = null;
  @tracked cancelling = false;

  form = null;
  invitePath = `/apim/dashboard/keys/${this.args.apiKey.id}/invite.json`;

  get canInvite() {
    return (
      this.currentUser.can_invite_to_forum &&
      this.siteSettings.allow_email_invites &&
      !this.groupUrl
    );
  }

  // Discourse has its own way to invite people to a group
  get groupUrl() {
    const { owner } = this.args.apiKey;
    return owner?.is_group
      ? getURL(`/g/${encodeURIComponent(owner.name)}`)
      : null;
  }

  get about() {
    const { invited, owner } = this.args.apiKey;

    if (invited) {
      return describeInvited(invited);
    }

    if (this.groupUrl) {
      return t("owner_invite.team_group");
    }

    return joinSentences(
      t(`owner_invite.${owner ? "team_member" : "nobody"}`),
      t(`owner_invite.${this.canInvite ? "choose_or_invite" : "choose"}`)
    );
  }

  // Discourse doesn't let them skip this, even though your team has invited them
  get needsApproval() {
    return (
      this.siteSettings.must_approve_users &&
      (this.canInvite || this.args.apiKey.invited)
    );
  }

  get startLabel() {
    return `discourse_apim.owner_invite.${this.args.apiKey.invited ? "again" : "start"}`;
  }

  @action
  registerForm(form) {
    this.form = form;
  }

  @action
  start() {
    this.draft = { ...this.args.invitation };
    focusAfterRender(".apim-owner-invite input");
  }

  @action
  stop() {
    this.draft = null;
    focusAfterRender(".apim-owner-invite .btn");
  }

  @action
  async send(data) {
    try {
      const apiKey = await ajax(this.invitePath, { type: "POST", data });
      this.draft = null;
      this.finish(apiKey, t("owner_invite.sent", apiKey.invited));
    } catch (error) {
      this.form.addError("email", {
        title: t("owner_invite.email"),
        message: extractError(error),
      });
    }
  }

  @action
  async cancel() {
    this.cancelling = true;

    try {
      const apiKey = await ajax(this.invitePath, { type: "DELETE" });
      this.finish(apiKey, t("owner_invite.cancelled"));
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.cancelling = false;
    }
  }

  finish(apiKey, message) {
    this.args.onChange(apiKey, message);
    focusAfterRender(".apim-owner-invite__about");
  }

  <template>
    <div class="apim-advice apim-owner-invite">
      <p class="apim-owner-invite__about" tabindex="-1">{{this.about}}</p>
      {{#if this.needsApproval}}
        <p>{{t "owner_invite.approval"}}</p>
      {{/if}}

      {{#if this.draft}}
        <Form
          @data={{this.draft}}
          @onRegisterApi={{this.registerForm}}
          @onSubmit={{this.send}}
          as |form|
        >
          <form.Field
            @format="full"
            @name="email"
            @title={{t "owner_invite.email"}}
            @type="input-email"
            @validation="required"
            as |field|
          >
            <field.Control autocomplete="off" />
          </form.Field>
          <form.Field
            @description={{t "owner_invite.message_about"}}
            @format="full"
            @name="message"
            @title={{t "owner_invite.message"}}
            @type="textarea"
            @validation="length:0,1000"
            as |field|
          >
            <field.Control @height={{90}} />
          </form.Field>
          <form.Actions>
            <form.Submit @label="discourse_apim.owner_invite.send" />
            <form.Button
              class="btn-flat"
              @action={{this.stop}}
              @label="cancel"
            />
          </form.Actions>
        </Form>
      {{else}}
        <div class="apim-actions">
          {{#if this.groupUrl}}
            <DButton
              class="btn-default btn-small"
              @href={{this.groupUrl}}
              @icon="user-group"
              @label="discourse_apim.owner_invite.open_group"
            />
          {{/if}}
          {{#if this.canInvite}}
            <DButton
              class="btn-default btn-small"
              @action={{this.start}}
              @disabled={{not @invitation}}
              @icon="envelope"
              @label={{this.startLabel}}
            />
          {{/if}}
          {{#if @apiKey.invited}}
            <DButton
              class="btn-default btn-small"
              @action={{this.cancel}}
              @isLoading={{this.cancelling}}
              @label="discourse_apim.owner_invite.cancel"
            />
          {{/if}}
        </div>
      {{/if}}
    </div>
  </template>
}
