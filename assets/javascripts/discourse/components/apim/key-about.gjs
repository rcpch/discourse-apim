import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import DButton from "discourse/ui-kit/d-button";
import { focusAfterRender, t } from "../../lib/apim.js";
import ApimAboutForm from "./about-form.gjs";

// Whose key it is and what it's for, in their own words
export default class ApimKeyAbout extends Component {
  @service siteSettings;

  @tracked changed = null;
  @tracked editing = false;

  get about() {
    return this.changed ?? this.args.apiKey;
  }

  get known() {
    return this.about.organisation || this.about.purpose;
  }

  get canEdit() {
    return this.args.canManage && this.args.apiKey.active;
  }

  get ask() {
    return (
      this.canEdit &&
      !this.args.hideQuestion &&
      !this.about.purpose &&
      this.siteSettings.discourse_apim_ask_purpose
    );
  }

  get id() {
    return `apim-about-${this.args.apiKey.id}`;
  }

  get editId() {
    return `${this.id}-edit`;
  }

  @action
  edit() {
    this.editing = true;
    focusAfterRender(`#${this.id} input`);
  }

  @action
  stopEditing() {
    this.editing = false;
    focusAfterRender(`#${this.editId}`);
  }

  @action
  async save(details) {
    const { key } = await ajax(`/apim/keys/${this.args.apiKey.id}.json`, {
      type: "PUT",
      data: details,
    });
    this.changed = key;
    this.stopEditing();
  }

  <template>
    {{#if this.editing}}
      <ApimAboutForm
        @buttonLabel="discourse_apim.about.save"
        @id={{this.id}}
        @onCancel={{this.stopEditing}}
        @onSave={{this.save}}
        @organisation={{this.about.organisation}}
        @purpose={{this.about.purpose}}
      />
    {{else if this.ask}}
      <div class="apim-advice apim-about">
        <p>{{t "about.ask"}}</p>
        <DButton
          class="btn-default btn-small"
          id={{this.editId}}
          @action={{this.edit}}
          @label="discourse_apim.about.add"
        />
      </div>
    {{else if this.known}}
      <div class="apim-about">
        <div>
          {{#if this.about.organisation}}
            <p><strong>{{this.about.organisation}}</strong></p>
          {{/if}}
          {{#if this.about.purpose}}
            <p class="apim-about__purpose">{{this.about.purpose}}</p>
          {{/if}}
        </div>
        {{#if this.canEdit}}
          <DButton
            class="btn-flat btn-small"
            id={{this.editId}}
            @action={{this.edit}}
            @ariaLabel="discourse_apim.about.edit"
            @icon="pencil"
            @title="discourse_apim.about.edit"
          />
        {{/if}}
      </div>
    {{/if}}
  </template>
}
