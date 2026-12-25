import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import DFilterInput from "discourse/ui-kit/d-filter-input";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { t } from "../../lib/apim.js";
import ApimApiSettings from "../modal/apim-api-settings.gjs";
import ApimAssistant from "./assistant.gjs";
import ApimConnection from "./connection.gjs";
import ApimRequest from "./request.gjs";

// Any fewer can be found by looking
const WORTH_FILTERING = 10;

export default class ApimReferenceApi extends Component {
  @service modal;

  @tracked newApi = null;
  @tracked filter = "";
  listUrl = getURL("/apim/reference");

  get api() {
    return this.newApi ?? this.args.api;
  }

  get documentUrl() {
    return this.api.document_path && getURL(this.api.document_path);
  }

  get canFilter() {
    return this.api.endpoints.length > WORTH_FILTERING;
  }

  get found() {
    const words = this.filter.toLowerCase().split(/\s+/).filter(Boolean);

    return this.api.endpoints.filter(({ http_method, url_path, name }) => {
      const text = `${http_method} ${url_path} ${name ?? ""}`.toLowerCase();
      return words.every((word) => text.includes(word));
    });
  }

  get groups() {
    const groups = new Map();

    this.found.forEach((endpoint) => {
      const { tag = "" } = endpoint;
      groups.set(tag, [...(groups.get(tag) ?? []), endpoint]);
    });

    return [...groups].map(([name, endpoints]) => ({ name, endpoints }));
  }

  get firstName() {
    const { name, http_method, url_path } = this.api.first;
    return name ?? `${http_method} ${url_path}`;
  }

  @action
  typeFilter(event) {
    this.filter = event.target.value;
  }

  @action
  openSettings() {
    this.modal.show(ApimApiSettings, {
      model: { api: this.api, onUpdate: this.update },
    });
  }

  @action
  update(api) {
    this.newApi = api;
  }

  <template>
    <div class="apim-page apim-reference">
      <header class="apim-reference__header">
        <a href={{this.listUrl}}>{{t "reference.title"}}</a>
        <h1 class="apim-reference__title">{{this.api.name}}</h1>
        {{#if this.api.description}}
          <div class="apim-prose">{{trustHTML this.api.description}}</div>
        {{/if}}
      </header>

      <section class="apim-section">
        <ApimConnection @api={{this.api}} />
        <div class="apim-actions">
          {{#if this.api.sign_up_path}}
            <DButton
              class="btn-primary"
              @href={{getURL this.api.sign_up_path}}
              @icon="key"
              @label="discourse_apim.plans.get_key"
            />
          {{/if}}
          {{#if this.documentUrl}}
            <a
              class="btn btn-default btn-icon-text"
              data-auto-route="true"
              download="openapi.json"
              href={{this.documentUrl}}
            >
              {{dIcon "download"}}
              <span class="d-button-label">{{t "reference.download"}}</span>
            </a>
          {{/if}}
          {{#if this.api.settings}}
            <DButton
              class="btn-default"
              @action={{this.openSettings}}
              @icon="gear"
              @label="discourse_apim.dashboard.settings"
            />
          {{/if}}
        </div>
        {{#if this.api.assistant_address}}
          <ApimAssistant
            @address={{this.api.assistant_address}}
            @topic="reference"
          />
        {{/if}}
      </section>

      {{#if this.api.first}}
        <section class="apim-section">
          <h2>{{t "reference.example"}}</h2>
          <p><a href={{getURL this.api.first.path}}>{{this.firstName}}</a></p>
          {{! Starts afresh when an admin chooses another }}
          {{#each (array this.api.first) key="id" as |endpoint|}}
            <ApimRequest
              @api={{this.api}}
              @endpoint={{endpoint}}
              @keys={{this.api.keys}}
              @signUpPath={{this.api.sign_up_path}}
            />
          {{/each}}
        </section>
      {{/if}}

      <section class="apim-section">
        <h2>{{t "reference.endpoints"}}</h2>
        {{#if this.canFilter}}
          <DFilterInput
            aria-label={{t "reference.filter"}}
            placeholder={{t "reference.filter"}}
            @filterAction={{this.typeFilter}}
            @icons={{hash left="magnifying-glass"}}
            @value={{this.filter}}
          />
        {{/if}}
        {{#each this.groups key="name" as |group|}}
          <div class="apim-endpoints">
            {{#if group.name}}
              <h3
                class="apim-subheading apim-endpoints__group"
              >{{group.name}}</h3>
            {{/if}}
            <ul class="apim-list">
              {{#each group.endpoints key="id" as |endpoint|}}
                <li class="apim-list__row apim-endpoints__endpoint">
                  <a href={{getURL endpoint.path}}>
                    <span class="apim-method">{{endpoint.http_method}}</span>
                    <code
                      class="apim-endpoints__path"
                    >{{endpoint.url_path}}</code>
                  </a>
                  {{#if endpoint.deprecated}}
                    <span class="apim-method --deprecated">
                      {{t "reference.deprecated"}}
                    </span>
                  {{/if}}
                  {{#if endpoint.name}}
                    <span class="apim-note">{{endpoint.name}}</span>
                  {{/if}}
                </li>
              {{/each}}
            </ul>
          </div>
        {{else}}
          <p class="apim-note">
            {{if
              this.filter
              (t "reference.no_matches")
              (t "reference.no_endpoints")
            }}
          </p>
        {{/each}}
      </section>
    </div>
  </template>
}
