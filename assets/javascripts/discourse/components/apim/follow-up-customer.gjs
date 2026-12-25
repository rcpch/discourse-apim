import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import {
  agreedWith,
  focusAfterRender,
  mailtoLink,
  t,
  whoAndWhat,
} from "../../lib/apim.js";
import ApimAgreement from "./agreement.gjs";
import ApimNote from "./note.gjs";
import ApimNoteForm from "./note-form.gjs";

// One customer to contact, with why, and everything you need to do it
export default class ApimFollowUpCustomer extends Component {
  @service composer;

  @tracked writingNote = false;

  get selector() {
    return `[data-key-id="${this.args.apiKey.id}"]`;
  }

  // Nothing if nobody's said, as there's no way for them to
  get agreed() {
    const agreed = agreedWith(this.args.apiKey);
    return agreed === "unknown" ? null : t(`agreed.${agreed}`);
  }

  get mailto() {
    const { email, draft } = this.args.customer;
    return mailtoLink(email, draft);
  }

  get emailLabel() {
    return t("follow_up.email", { address: this.args.customer.email });
  }

  get noContact() {
    const { email, can_message } = this.args.customer;
    return !email && !can_message;
  }

  @action
  label(name) {
    return t(`follow_up.${name}_customer`, {
      customer: this.args.apiKey.customer,
    });
  }

  @action
  message() {
    const { owner } = this.args.apiKey;
    const { draft } = this.args.customer;

    this.composer.openNewMessage({
      recipients: owner.name,
      hasGroups: owner.is_group,
      title: draft.title,
      body: draft.body,
    });
  }

  @action
  startNote() {
    this.writingNote = true;
    focusAfterRender(`${this.selector} textarea`);
  }

  @action
  cancelNote() {
    this.writingNote = false;
    focusAfterRender(`${this.selector} .apim-add-note`);
  }

  @action
  async saveNote() {
    await this.args.onNote();
    this.writingNote = false;
    focusAfterRender(`${this.selector} .apim-add-note`);
  }

  <template>
    <li
      class="apim-list__row apim-follow-up__customer"
      data-key-id={{@apiKey.id}}
    >
      <div class="apim-follow-up__who">
        <button
          class="apim-link"
          type="button"
          {{on "click" (fn @onOpen @apiKey)}}
        >
          {{~@apiKey.customer~}}
        </button>
        {{#each @customer.others key="id" as |other|}}
          <button
            class="apim-link"
            type="button"
            {{on "click" (fn @onOpen other)}}
          >{{other.customer}}</button>
        {{/each}}
        <span class="apim-table__about">{{whoAndWhat @apiKey}}</span>
        {{#if @canManage}}
          <ApimAgreement @apiKey={{@apiKey}} @onChoose={{@onAgree}} />
        {{else if this.agreed}}
          <span class="apim-table__tag">{{this.agreed}}</span>
        {{/if}}
      </div>

      <div class="apim-follow-up__why">
        {{#each @customer.reasons as |reason index|}}
          <p>{{reason}}</p>
          {{#if (and @apiKey.plan_request (eq index 0))}}
            <p class="apim-quote">{{@apiKey.plan_request.reason}}</p>
          {{/if}}
        {{/each}}
        {{#if @customer.suggestion}}
          <p>{{@customer.suggestion}}</p>
        {{/if}}
        {{#if @customer.note}}
          <ApimNote @note={{@customer.note}} />
        {{/if}}
        {{#if @customer.message}}
          <ApimNote @note={{@customer.message}} />
        {{/if}}

        {{#if this.writingNote}}
          <ApimNoteForm
            @keyId={{@apiKey.id}}
            @onCancel={{this.cancelNote}}
            @onSave={{this.saveNote}}
          />
        {{else}}
          <div class="apim-actions">
            {{#if @apiKey.plan_request.path}}
              <DButton
                class="btn-primary btn-small"
                @href={{getURL @apiKey.plan_request.path}}
                @label="discourse_apim.plan_request.answer"
                @translatedAriaLabel={{this.label "answer"}}
              />
            {{/if}}
            {{#if @customer.email}}
              <a
                class="btn btn-default btn-small btn-icon-text apim-email"
                href={{this.mailto}}
              >
                {{dIcon "envelope"}}
                <span class="d-button-label">{{this.emailLabel}}</span>
              </a>
            {{/if}}
            {{#if @customer.can_message}}
              <DButton
                class="btn-default btn-small"
                @action={{this.message}}
                @icon="comment"
                @label="discourse_apim.follow_up.message"
                @translatedAriaLabel={{this.label "message"}}
              />
            {{/if}}
            {{#if (and this.noContact @canManage)}}
              <DButton
                class="btn-default btn-small"
                @action={{fn @onOpen @apiKey}}
                @icon="user-plus"
                @label="discourse_apim.follow_up.add_contact"
              />
            {{/if}}
            <DButton
              class="btn-default btn-small apim-add-note"
              @action={{this.startNote}}
              @icon="pencil"
              @label="discourse_apim.notes.add"
              @translatedAriaLabel={{this.label "note"}}
            />
          </div>
          {{#if this.noContact}}
            <p class="apim-note">{{t "follow_up.no_contact"}}</p>
          {{/if}}
        {{/if}}
      </div>
    </li>
  </template>
}
