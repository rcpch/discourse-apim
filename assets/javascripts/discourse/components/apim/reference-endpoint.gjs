import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import getURL from "discourse/lib/get-url";
import Category from "discourse/models/category";
import DButton from "discourse/ui-kit/d-button";
import DCopyButton from "discourse/ui-kit/d-copy-button";
import { ago, t } from "../../lib/apim.js";
import ApimFields from "./fields.gjs";
import ApimRequest from "./request.gjs";

// Any more are hidden until they're asked for
const FEW_FIELDS = 10;

const replies = ({ replies: count }) => t("reference.replies", { count });
const isShort = ({ fields }) => fields.length <= FEW_FIELDS;
const fieldCount = ({ fields }) =>
  t("reference.fields", { count: fields.length });

export default class ApimReferenceEndpoint extends Component {
  @service composer;
  @service currentUser;
  @service siteSettings;

  @tracked newEndpoint = null;

  get endpoint() {
    return this.newEndpoint ?? this.args.endpoint;
  }

  get label() {
    const { http_method, url_path } = this.endpoint;
    return `${http_method} ${url_path}`;
  }

  get title() {
    return this.endpoint.name ?? this.endpoint.url_path;
  }

  get address() {
    return this.endpoint.api.base_url + this.endpoint.url_path;
  }

  @action
  update(endpoint) {
    this.newEndpoint = endpoint;
  }

  @action
  ask() {
    const { discourse_apim_questions_category: category } = this.siteSettings;

    this.composer.openNewTopic({
      category: category && Category.findById(category),
      // So that it's listed here afterwards
      body: `${t("reference.question_about", { endpoint: `\`${this.label}\`` })}\n\n`,
    });
  }

  <template>
    <div class="apim-page apim-reference">
      <header class="apim-reference__header">
        <a href={{getURL this.endpoint.api.path}}>{{this.endpoint.api.name}}</a>
        <h1 class="apim-reference__title">{{this.title}}</h1>
        <p class="apim-reference__address">
          <span class="apim-method">{{this.endpoint.http_method}}</span>
          <code>{{this.address}}</code>
          <DCopyButton
            @ariaLabel="discourse_apim.reference.copy_address"
            @copyClass="btn-flat"
            @translatedLabelAfterCopy={{t "key.copied"}}
            @value={{this.address}}
          />
        </p>
        {{#if this.endpoint.deprecated}}
          <p class="apim-advice">{{t "reference.deprecated_note"}}</p>
        {{/if}}
        {{#if this.endpoint.description}}
          <div class="apim-prose">{{trustHTML this.endpoint.description}}</div>
        {{/if}}
      </header>

      <section class="apim-section">
        <h2>{{t "reference.request"}}</h2>
        {{#if this.endpoint.wildcard}}
          <p>{{t "reference.wildcard"}}</p>
        {{else}}
          <ApimRequest
            @api={{this.endpoint.api}}
            @canEdit={{this.endpoint.can_edit}}
            @endpoint={{this.endpoint}}
            @keys={{this.endpoint.keys}}
            @onEdit={{this.update}}
            @signUpPath={{this.endpoint.sign_up_path}}
          />
        {{/if}}

        {{#if this.endpoint.parameters}}
          <h3 class="apim-subheading">{{t "reference.parameters"}}</h3>
          <ApimFields @fields={{this.endpoint.parameters}} />
        {{/if}}
        {{#if this.endpoint.request_body.fields}}
          <h3 class="apim-subheading">{{t "reference.body"}}</h3>
          <ApimFields @fields={{this.endpoint.request_body.fields}} />
        {{/if}}
      </section>

      {{#if this.endpoint.responses}}
        <section class="apim-section">
          <h2>{{t "reference.responses"}}</h2>
          {{#each this.endpoint.responses key="code" as |response|}}
            <div class="apim-response">
              <div class="apim-response__about">
                <span class="apim-method">{{response.code}}</span>
                {{#if response.description}}
                  <div class="apim-prose">
                    {{trustHTML response.description}}
                  </div>
                {{/if}}
              </div>
              {{#if response.fields}}
                <details class="apim-more" open={{isShort response}}>
                  <summary class="apim-more__summary">{{fieldCount
                      response
                    }}</summary>
                  <ApimFields @fields={{response.fields}} @response={{true}} />
                </details>
              {{else if response.type}}
                <p class="apim-note">{{response.type}}</p>
              {{/if}}
            </div>
          {{/each}}
        </section>
      {{/if}}

      <section class="apim-section">
        <h2>{{t "reference.discussions"}}</h2>
        {{#if this.endpoint.topics}}
          <ul class="apim-list">
            {{#each this.endpoint.topics as |topic|}}
              <li class="apim-list__row apim-topic">
                <a href={{getURL topic.path}}>{{topic.title}}</a>
                <span class="apim-note">
                  {{replies topic}},
                  {{ago topic.active_at}}
                </span>
              </li>
            {{/each}}
          </ul>
        {{else}}
          <p class="apim-note">{{t "reference.no_discussions"}}</p>
        {{/if}}
        <div class="apim-actions">
          {{#if this.currentUser.can_create_topic}}
            <DButton
              class="btn-default"
              @action={{this.ask}}
              @icon="far-pen-to-square"
              @label="discourse_apim.reference.ask"
            />
          {{/if}}
          {{#if this.endpoint.topics}}
            <DButton
              class="btn-flat"
              @href={{getURL this.endpoint.search_path}}
              @icon="magnifying-glass"
              @label="discourse_apim.reference.search"
            />
          {{/if}}
        </div>
      </section>
    </div>
  </template>
}
