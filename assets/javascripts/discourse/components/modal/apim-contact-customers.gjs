import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { extractError, popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DCopyButton from "discourse/ui-kit/d-copy-button";
import DModal from "discourse/ui-kit/d-modal";
import DModalCancel from "discourse/ui-kit/d-modal-cancel";
import {
  focusAfterRender,
  formatNumber,
  ignoreEnter,
  joinList,
  t,
} from "../../lib/apim.js";
import ApimPeopleFieldset, { chosenPeople } from "../apim/people-fieldset.gjs";

const WINDOW = ".apim-contact-customers-modal";

// Writes to lots of customers at once, without telling any of them who else has been written to.
// Your team has to email the ones it can't message here, so gets their addresses to copy.
export default class ApimContactCustomers extends Component {
  @service dialog;
  @service toasts;

  @tracked contacts = null;
  @tracked flash = null;
  @tracked flashType = null;
  @tracked form = null;
  @tracked sending = false;
  @tracked sent = false;

  draft = null;

  constructor() {
    super(...arguments);
    this.load();
  }

  get canMessage() {
    return this.contacts?.addressees.length > 0;
  }

  get chosen() {
    return chosenPeople(this.form);
  }

  get sendLabel() {
    return this.#count("send", this.chosen.length);
  }

  // Outlook needs these between them, and other email programs don't mind
  get addresses() {
    return this.contacts.emails.join("; ");
  }

  get copyLabel() {
    return this.#count("copy", this.contacts.emails.length);
  }

  get unreachable() {
    return this.#count("unreachable", this.contacts.unreachable.length);
  }

  async load() {
    try {
      const contacts = await ajax("/apim/dashboard/messages/new.json", {
        data: { key_ids: this.args.model.keys.map(({ id }) => id).join(",") },
      });
      this.draft = {
        title: "",
        message: "",
        people: contacts.addressees.map(
          ({ customer, name, plans, key_ids }) => ({
            name: customer,
            about: joinList(`@${name}`, ...plans),
            key_ids,
            chosen: true,
          })
        ),
      };
      this.contacts = contacts;
      focusAfterRender(
        `${WINDOW} :is(.d-modal__body, .d-modal__footer) :is(input, button)`
      );
    } catch (error) {
      this.args.closeModal();
      popupAjaxError(error);
    }
  }

  @action
  registerForm(form) {
    this.form = form;
  }

  @action
  async send({ title, message }) {
    this.sending = true;
    this.flash = null;

    try {
      const { sent } = await ajax("/apim/dashboard/messages.json", {
        type: "POST",
        data: {
          key_ids: this.chosen.flatMap(({ key_ids }) => key_ids).join(","),
          title,
          message,
        },
      });
      this.sent = true;

      if (this.contacts.emails.length) {
        this.flash = this.#count("sent_some", sent);
        this.flashType = "success";
        focusAfterRender(`${WINDOW} .copy-button`);
      } else {
        this.args.closeModal();
        this.toasts.success({
          duration: "long",
          data: { message: this.#count("sent", sent) },
        });
      }
    } catch (error) {
      this.flash = extractError(error);
      this.flashType = "error";
    } finally {
      this.sending = false;
    }
  }

  // It's easy to click outside a window by mistake
  @action
  confirmClose() {
    const written = this.form?.get("title") || this.form?.get("message");
    return (
      !written ||
      this.sent ||
      this.dialog.confirm({
        message: t("contact_customers.discard"),
        confirmButtonLabel: "post.cancel_composer.discard",
      })
    );
  }

  @action
  async cancel() {
    if (await this.confirmClose()) {
      this.args.closeModal();
    }
  }

  #count(name, count) {
    return t(`contact_customers.${name}`, {
      count,
      number: formatNumber(count),
    });
  }

  <template>
    <DModal
      class="apim-contact-customers-modal"
      @beforeClose={{this.confirmClose}}
      @closeModal={{@closeModal}}
      @flash={{this.flash}}
      @flashType={{this.flashType}}
      @submitOnEnter={{false}}
      @title={{t "contact_customers.title"}}
    >
      <:body>
        <DConditionalLoadingSpinner @condition={{not this.contacts}}>
          {{#if this.canMessage}}
            <p>
              {{t "contact_customers.about"}}
              {{#if this.contacts.emails}}
                {{t "contact_customers.some_by_email"}}
              {{/if}}
            </p>
            <Form
              @data={{this.draft}}
              @onRegisterApi={{this.registerForm}}
              @onSubmit={{this.send}}
              as |form|
            >
              <form.Field
                @format="full"
                @name="title"
                @title={{t "contact_customers.message_title"}}
                @type="input"
                @validation="required:trim"
                as |field|
              >
                <field.Control {{on "keydown" ignoreEnter}} />
              </form.Field>
              <form.Field
                @format="full"
                @name="message"
                @title={{t "contact_customers.message"}}
                @type="textarea"
                @validation="required:trim"
                as |field|
              >
                <field.Control @height={{200}} />
              </form.Field>
              {{#unless this.sent}}
                <ApimPeopleFieldset
                  @form={{form}}
                  @formApi={{this.form}}
                  @title={{t "contact_customers.who"}}
                />
              {{/unless}}
            </Form>
          {{/if}}

          {{#if this.contacts.emails}}
            <section class="apim-contact-customers-modal__section">
              <h2 class="apim-subheading">{{t "contact_customers.email"}}</h2>
              <p>{{t "contact_customers.email_about"}}</p>
              <DCopyButton
                @copyClass="btn-default"
                @translatedLabel={{this.copyLabel}}
                @translatedLabelAfterCopy={{t "key.copied"}}
                @value={{this.addresses}}
              />
              <details class="apim-more">
                <summary class="apim-more__summary">{{t
                    "contact_customers.show_addresses"
                  }}</summary>
                <ul class="apim-contact-customers-modal__list">
                  {{#each this.contacts.emails as |email|}}
                    <li>{{email}}</li>
                  {{/each}}
                </ul>
              </details>
            </section>
          {{/if}}

          {{#if this.contacts.unreachable}}
            <section class="apim-contact-customers-modal__section">
              <h2 class="apim-subheading">{{this.unreachable}}</h2>
              <p>{{t "contact_customers.unreachable_about"}}</p>
              <ul class="apim-contact-customers-modal__list">
                {{#each this.contacts.unreachable as |customer|}}
                  <li>{{customer}}</li>
                {{/each}}
              </ul>
            </section>
          {{/if}}
        </DConditionalLoadingSpinner>
      </:body>
      <:footer>
        {{#if (and this.canMessage (not this.sent))}}
          <DButton
            class="btn-primary"
            @action={{this.form.submit}}
            @disabled={{not this.chosen.length}}
            @isLoading={{this.sending}}
            @translatedLabel={{this.sendLabel}}
          />
          <DModalCancel @close={{this.cancel}} />
        {{else}}
          <DButton class="btn-default" @action={{@closeModal}} @label="close" />
        {{/if}}
      </:footer>
    </DModal>
  </template>
}
