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
    const people = this.form?.get("people") ?? [];
    return people.filter(({ chosen }) => chosen);
  }

  get allChosen() {
    return this.chosen.length === this.draft.people.length;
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
  toggleAll() {
    const chosen = !this.allChosen;
    this.form.set(
      "people",
      this.form.get("people").map((person) => ({ ...person, chosen }))
    );
  }

  // It would send them all, as the browser takes it to mean that the form's finished
  @action
  ignoreEnter(event) {
    if (event.key === "Enter") {
      event.preventDefault();
    }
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
      email,
      about: this.#describe(email, keys),
      key_ids: keys.map(({ id }) => id),
      chosen: true,
    }));
  }

  #describe(email, keys) {
    const names = keys
      // If somebody on your team has it, it's them that it's named after
      .map((key) => key.organisation ?? (key.owner ? null : key.customer))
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

          <form.Fieldset
            class="apim-bulk-invite-modal__people"
            @title={{t "bulk_invite.who"}}
          >
            {{#if this.leftOut}}
              <p class="apim-note">{{this.leftOut}}</p>
            {{/if}}
            <DButton
              class="btn-default btn-small"
              @action={{this.toggleAll}}
              @label={{if
                this.allChosen
                "discourse_apim.bulk_invite.choose_none"
                "discourse_apim.bulk_invite.choose_all"
              }}
            />
            <form.Collection @name="people" as |collection index person|>
              <collection.Field
                @name="chosen"
                @title={{person.email}}
                @type="checkbox"
                as |field|
              >
                <field.Control {{on "keydown" this.ignoreEnter}}>
                  {{person.about}}
                </field.Control>
              </collection.Field>
            </form.Collection>
          </form.Fieldset>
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
