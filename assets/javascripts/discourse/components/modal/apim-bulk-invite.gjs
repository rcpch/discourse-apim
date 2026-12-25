import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { extractError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import DModalCancel from "discourse/ui-kit/d-modal-cancel";
import { focusAfterRender, formatNumber, t } from "../../lib/apim.js";
import ApimPeopleFieldset, { chosenPeople } from "../apim/people-fieldset.gjs";

// Asks lots of customers to join at once, so that they can see their keys
export default class ApimBulkInvite extends Component {
  @service siteSettings;
  @service toasts;

  @tracked flash = null;
  @tracked form = null;
  @tracked sending = false;

  draft = { message: this.args.model.message, people: this.#findPeople() };

  willDestroy() {
    super.willDestroy(...arguments);
    focusAfterRender("[data-filter='needs_owner']", { onlyIfLost: true });
  }

  get chosen() {
    return chosenPeople(this.form);
  }

  get sendLabel() {
    return this.#count("send", this.chosen.length);
  }

  get leftOut() {
    const { keys } = this.args.model;
    const count = keys.filter(({ invite_email }) => !invite_email).length;
    return count ? this.#count("left_out", count) : null;
  }

  @action
  registerForm(form) {
    this.form = form;
  }

  @action
  async send({ message }) {
    const { closeModal, model } = this.args;
    this.sending = true;
    this.flash = null;

    try {
      const { keys } = await ajax("/apim/dashboard/invites.json", {
        type: "POST",
        data: {
          key_ids: this.chosen.flatMap(({ key_ids }) => key_ids).join(","),
          message,
        },
      });
      const people = new Set(keys.map(({ invited }) => invited.email));

      model.onUpdate(keys);
      closeModal();
      this.toasts.success({
        duration: "long",
        data: { message: this.#count("sent", people.size) },
      });
    } catch (error) {
      this.flash = extractError(error);
    } finally {
      this.sending = false;
    }
  }

  // Once each, however many keys are theirs
  #findPeople() {
    const people = new Map();

    for (const key of this.args.model.keys) {
      const email = key.invite_email;

      if (email) {
        people.set(email, [...(people.get(email) ?? []), key]);
      }
    }

    return [...people].map(([email, keys]) => ({
      name: email,
      about: this.#describe(email, keys),
      key_ids: keys.map(({ id }) => id),
      chosen: true,
    }));
  }

  #describe(email, keys) {
    const names = keys
      .map(
        (key) =>
          key.organisation ??
          key.name_from_team ??
          // Somebody on your team
          (key.owner ? null : key.customer)
      )
      .filter((name) => name && name.toLowerCase() !== email);
    const what =
      keys.length > 1
        ? t("bulk_invite.keys", { number: formatNumber(keys.length) })
        : keys[0].name;
    const calls = keys.reduce((sum, key) => sum + key.calls, 0);

    return [
      ...new Set(names),
      what,
      ...(this.args.model.usageKnown ? [this.#count("calls", calls)] : []),
    ].join(", ");
  }

  #count(name, count) {
    return t(`bulk_invite.${name}`, { count, number: formatNumber(count) });
  }

  <template>
    <DModal
      class="apim-bulk-invite-modal"
      @closeModal={{@closeModal}}
      @flash={{this.flash}}
      @flashType="error"
      @submitOnEnter={{false}}
      @title={{t "bulk_invite.title"}}
    >
      <:body>
        <p>{{t "bulk_invite.about"}}</p>
        {{#if this.siteSettings.must_approve_users}}
          <p>{{t "owner_invite.approval"}}</p>
        {{/if}}

        <Form
          @data={{this.draft}}
          @onRegisterApi={{this.registerForm}}
          @onSubmit={{this.send}}
          as |form|
        >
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

          <ApimPeopleFieldset
            @form={{form}}
            @formApi={{this.form}}
            @title={{t "bulk_invite.who"}}
          >
            {{#if this.leftOut}}
              <p class="apim-note">{{this.leftOut}}</p>
            {{/if}}
          </ApimPeopleFieldset>
        </Form>
      </:body>
      <:footer>
        <DButton
          class="btn-primary"
          @action={{this.form.submit}}
          @disabled={{not this.chosen.length}}
          @isLoading={{this.sending}}
          @translatedLabel={{this.sendLabel}}
        />
        <DModalCancel @close={{@closeModal}} />
      </:footer>
    </DModal>
  </template>
}
