import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { extractError, popupAjaxError } from "discourse/lib/ajax-error";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import DCopyButton from "discourse/ui-kit/d-copy-button";
import DHighlightedCode from "discourse/ui-kit/d-highlighted-code";
import DNativeSelect from "discourse/ui-kit/d-native-select";
import DTabs from "discourse/ui-kit/d-tabs";
import {
  confirmedRequest,
  focusAfterRender,
  formatNumber,
  t,
} from "../../lib/apim.js";
import { LANGUAGE_NAMES, writeSample } from "../../lib/samples.js";

const LANGUAGE_CHOICE = "apim-language";

const keyLabel = ({ name, group }) => (group ? `${name} (${group})` : name);

// An example of calling an endpoint, which people can fill their key into, change, and
// send from here if an admin allows it
export default class ApimRequest extends Component {
  @service dialog;
  @service keyValueStore;

  @tracked language = this.keyValueStore.get(LANGUAGE_CHOICE) || "curl";
  @tracked keyId = this.args.keys[0]?.id;
  @tracked secret = null;
  @tracked revealing = false;

  @tracked draft = null;
  @tracked parameters = { ...this.args.endpoint.example.parameters };
  @tracked bodyText = this.exampleBody;
  @tracked saving = false;
  @tracked error = null;
  @tracked result = null;

  languages = LANGUAGE_NAMES;

  get isJson() {
    return this.args.endpoint.request_body?.content_type.includes("json");
  }

  get exampleBody() {
    const { example, request_body } = this.args.endpoint;

    if (!request_body) {
      return null;
    }

    return this.isJson
      ? JSON.stringify(example.body ?? {}, null, 2)
      : String(example.body ?? "");
  }

  // What they've typed, or null if it's not finished
  get body() {
    if (!this.isJson) {
      return { value: this.bodyText ?? undefined };
    }

    try {
      return { value: JSON.parse(this.bodyText) };
    } catch {
      return null;
    }
  }

  get code() {
    const { api, endpoint } = this.args;

    return this.body
      ? writeSample(this.language, {
          api,
          endpoint,
          parameters: this.parameters,
          body: this.body.value,
          key: this.secret,
        })
      : null;
  }

  get languageNote() {
    return this.language === "javascript" ? t("request.not_in_browsers") : null;
  }

  get hasGaps() {
    return this.args.endpoint.parameters.some(
      ({ name, required }) => required && !this.parameters[name]
    );
  }

  get canTry() {
    const { keys, endpoint, canEdit } = this.args;
    return canEdit || (endpoint.try_it && keys.length > 0);
  }

  get canSend() {
    return this.args.keys.length > 0;
  }

  get hasChoice() {
    return this.args.keys.length > 1;
  }

  get signUpUrl() {
    const { endpoint, signUpPath } = this.args;
    return endpoint.try_it && signUpPath ? getURL(signUpPath) : null;
  }

  // FormKit doesn't allow every name that a parameter can have
  get fields() {
    return this.args.endpoint.parameters.map((parameter, index) => ({
      ...parameter,
      field: `parameter_${index}`,
      validation: parameter.required ? "required:trim" : null,
    }));
  }

  get id() {
    return `apim-request-${this.args.idSuffix ?? "main"}`;
  }

  get resultId() {
    return `${this.id}-result`;
  }

  get revealLabel() {
    return `discourse_apim.request.${this.secret ? "hide_key" : "fill_in_key"}`;
  }

  get status() {
    const { status, milliseconds } = this.result;
    return t("request.answered", {
      status,
      milliseconds: formatNumber(milliseconds),
    });
  }

  get notText() {
    const { bytes, content_type } = this.result;
    return t("request.not_text", {
      type: content_type,
      size: formatNumber(Math.ceil(bytes / 1024)),
    });
  }

  @action
  chooseLanguage(language) {
    this.language = language;
    this.keyValueStore.set({ key: LANGUAGE_CHOICE, value: language });
  }

  @action
  chooseKey(id) {
    this.keyId = id;
    this.secret = null;
  }

  @action
  async toggleKey() {
    if (this.secret) {
      this.secret = null;
      return;
    }

    this.revealing = true;

    try {
      const secrets = await confirmedRequest(
        this.dialog,
        `/apim/keys/${this.keyId}/reveal.json`,
        "POST"
      );
      // If they're replacing it, new code should use the new one
      this.secret = secrets && (secrets.replacement || secrets.current);
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.revealing = false;
    }

    focusAfterRender(`#${this.id} .apim-request__key`, { onlyIfLost: true });
  }

  @action
  toggleForm() {
    this.draft = this.draft ? null : this.#newDraft();
  }

  // Changes the code above as they type
  @action
  change(field, value) {
    const parameter = this.fields.find((item) => item.field === field);

    if (parameter) {
      this.parameters = { ...this.parameters, [parameter.name]: value ?? "" };
    } else {
      this.bodyText = value ?? "";
    }
  }

  @action
  validateBody(name, _value, { addError }) {
    if (!this.body) {
      addError(name, {
        title: t("request.body"),
        message: t("request.not_json"),
      });
    }
  }

  @action
  async send() {
    if (!this.canSend) {
      return;
    }

    this.error = null;
    this.result = null;
    const { api, endpoint, onSent } = this.args;

    try {
      this.result = await ajax(`/apim/keys/${this.keyId}/try.json`, {
        type: "POST",
        // As text, so that it doesn't end up in the server's logs
        contentType: "text/plain",
        processData: false,
        data: JSON.stringify({
          api: api.id,
          endpoint: endpoint.id,
          parameters: this.parameters,
          body: this.bodyText,
        }),
      });
      onSent?.();
    } catch (error) {
      this.error = extractError(error);
    }

    focusAfterRender(`#${this.resultId}`);
  }

  async save(changes) {
    this.saving = true;
    const { api, endpoint, onEdit } = this.args;

    try {
      onEdit(
        await ajax("/apim/apis.json", {
          type: "PUT",
          data: { api: api.id, endpoint: endpoint.id, ...changes },
        })
      );
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.saving = false;
    }
  }

  @action
  allowTrying(event) {
    this.save({ try_it: event.target.checked });
  }

  @action
  saveExample() {
    const parameters = Object.fromEntries(
      Object.entries(this.parameters).filter(([, value]) => value !== "")
    );
    this.save({
      example: JSON.stringify({ parameters, body: this.body?.value }),
    });
  }

  @action
  async resetExample() {
    await this.save({ example: "" });
    this.parameters = { ...this.args.endpoint.example.parameters };
    this.bodyText = this.exampleBody;
    this.draft = this.#newDraft();
    focusAfterRender(`#${this.id} .apim-request__save`);
  }

  #newDraft() {
    const values = this.fields.map(({ field, name }) => [
      field,
      this.parameters[name] ?? "",
    ]);
    return { ...Object.fromEntries(values), body: this.bodyText ?? "" };
  }

  <template>
    <div class="apim-request" id={{this.id}}>
      <DTabs
        @active={{this.language}}
        @label={{t "request.language"}}
        @onActivate={{this.chooseLanguage}}
        as |tabs|
      >
        {{#each this.languages as |language|}}
          <tabs.Tab @key={{language.id}} @label={{language.name}}>
            {{#if this.code}}
              <DHighlightedCode
                @code={{this.code}}
                @lang={{language.highlight}}
              />
            {{else}}
              <p class="apim-note">{{t "request.not_json"}}</p>
            {{/if}}
          </tabs.Tab>
        {{/each}}
      </DTabs>

      {{#if @endpoint.made_up}}
        <p class="apim-note">
          {{t "request.made_up"}}
          {{if @canEdit (t "request.made_up_edit")}}
        </p>
      {{/if}}
      {{#if this.hasGaps}}
        <p class="apim-note">{{t "request.gaps"}}</p>
      {{/if}}
      {{#if this.languageNote}}
        <p class="apim-note">{{this.languageNote}}</p>
      {{/if}}

      <div class="apim-actions">
        {{#if this.code}}
          <DCopyButton
            @copyClass="btn-default"
            @translatedLabel={{t "request.copy"}}
            @translatedLabelAfterCopy={{t "key.copied"}}
            @value={{this.code}}
          />
        {{/if}}
        {{#if this.canSend}}
          {{#if this.hasChoice}}
            <DNativeSelect
              aria-label={{t "request.which_key"}}
              class="apim-select"
              @includeNone={{false}}
              @onChange={{this.chooseKey}}
              @value={{this.keyId}}
              as |select|
            >
              {{#each @keys as |key|}}
                <select.Option @value={{key.id}}>{{keyLabel
                    key
                  }}</select.Option>
              {{/each}}
            </DNativeSelect>
          {{/if}}
          <DButton
            class="btn-default apim-request__key"
            @action={{this.toggleKey}}
            @icon="key"
            @isLoading={{this.revealing}}
            @label={{this.revealLabel}}
          />
        {{/if}}
        {{#if this.canTry}}
          <DButton
            class="btn-default apim-request__try"
            @action={{this.toggleForm}}
            @ariaExpanded={{if this.draft true false}}
            @icon="paper-plane"
            @label={{if
              @canEdit
              "discourse_apim.request.try_or_edit"
              "discourse_apim.request.try_it"
            }}
          />
        {{else if this.signUpUrl}}
          <a class="btn btn-default" href={{this.signUpUrl}}>
            {{t "request.get_key_to_try"}}
          </a>
        {{/if}}
      </div>

      {{#if this.draft}}
        <div class="apim-request__form">
          <Form
            @data={{this.draft}}
            @onSet={{this.change}}
            @onSubmit={{this.send}}
            as |form|
          >
            {{#each this.fields key="field" as |item|}}
              <form.Field
                @format="full"
                @name={{item.field}}
                @title={{item.name}}
                @type={{if item.allowed "custom" "input"}}
                @validation={{item.validation}}
                as |field|
              >
                {{#if item.allowed}}
                  <field.Control>
                    <DNativeSelect
                      class="apim-select"
                      id={{field.id}}
                      @onChange={{field.set}}
                      @value={{field.value}}
                      as |select|
                    >
                      {{#each item.allowed as |choice|}}
                        <select.Option
                          @value={{choice}}
                        >{{choice}}</select.Option>
                      {{/each}}
                    </DNativeSelect>
                  </field.Control>
                {{else}}
                  <field.Control />
                {{/if}}
              </form.Field>
            {{/each}}

            {{#if @endpoint.request_body}}
              <form.Field
                @format="full"
                @name="body"
                @showOptional={{false}}
                @title={{t "request.body"}}
                @type="textarea"
                @validate={{this.validateBody}}
                as |field|
              >
                <field.Control class="apim-request__body" spellcheck="false" />
              </form.Field>
            {{/if}}

            {{#if this.canSend}}
              <p class="apim-advice">{{t "request.real_call"}}</p>
            {{else}}
              <p class="apim-note">{{t "request.no_key"}}</p>
            {{/if}}

            <form.Actions>
              {{#if this.canSend}}
                <form.Submit @label="discourse_apim.request.send" />
              {{/if}}
              {{#if @canEdit}}
                <form.Button
                  class="btn-default apim-request__save"
                  @action={{this.saveExample}}
                  @disabled={{not this.body}}
                  @isLoading={{this.saving}}
                  @label="discourse_apim.request.save_example"
                />
                {{#if @endpoint.customised}}
                  <form.Button
                    class="btn-flat"
                    @action={{this.resetExample}}
                    @label="discourse_apim.request.reset_example"
                  />
                {{/if}}
              {{/if}}
            </form.Actions>
          </Form>

          {{#if @canEdit}}
            <label class="checkbox-label">
              <input
                checked={{@endpoint.try_it}}
                type="checkbox"
                {{on "change" this.allowTrying}}
              />
              {{t "request.allow_trying"}}
            </label>
          {{/if}}
        </div>

        {{#if this.error}}
          <p
            class="apim-advice --needs-attention"
            id={{this.resultId}}
            tabindex="-1"
          >{{this.error}}</p>
        {{else if this.result}}
          <div class="apim-request__result" id={{this.resultId}} tabindex="-1">
            <p><strong>{{this.status}}</strong></p>
            {{#if this.result.title}}
              <p>{{this.result.title}}. {{this.result.advice}}</p>
            {{/if}}
            {{#if this.result.bytes}}
              <p class="apim-note">{{this.notText}}</p>
            {{else if this.result.body}}
              <DHighlightedCode @code={{this.result.body}} @lang="json" />
              {{#if this.result.cut_short}}
                <p class="apim-note">{{t "request.cut_short"}}</p>
              {{/if}}
            {{/if}}
          </div>
        {{/if}}
      {{/if}}
    </div>
  </template>
}
