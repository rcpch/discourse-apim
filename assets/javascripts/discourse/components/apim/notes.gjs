import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import { focusAfterRender, t } from "../../lib/apim.js";
import ApimNote from "./note.gjs";
import ApimNoteForm from "./note-form.gjs";

// What your team has written about a customer, latest first
export default class ApimNotes extends Component {
  @service dialog;

  @tracked changed = null;
  @tracked writing = false;

  get notes() {
    return this.changed ?? this.args.notes;
  }

  change(notes) {
    this.changed = notes;
    this.args.onChange?.();
  }

  @action
  start() {
    this.writing = true;
    focusAfterRender(".apim-notes textarea");
  }

  @action
  stop() {
    this.writing = false;
    focusAfterRender(".apim-notes .apim-add-note");
  }

  @action
  save(notes) {
    this.change(notes);
    this.stop();
  }

  @action
  remove(note) {
    this.dialog.deleteConfirm({
      message: t("notes.remove_confirm"),
      didConfirm: async () => {
        try {
          const { notes } = await ajax(
            `/apim/follow-ups/${this.args.keyId}/notes/${note.id}.json`,
            { type: "DELETE" }
          );
          this.change(notes);
          focusAfterRender(".apim-notes .apim-add-note");
        } catch (error) {
          popupAjaxError(error);
        }
      },
    });
  }

  <template>
    <div class="apim-notes">
      <h2 class="apim-small-heading">{{t "notes.title"}}</h2>
      <p class="apim-note">{{t "notes.about"}}</p>

      {{#if this.writing}}
        <ApimNoteForm
          @keyId={{@keyId}}
          @onCancel={{this.stop}}
          @onSave={{this.save}}
        />
      {{else}}
        <div>
          <DButton
            class="btn-default btn-small apim-add-note"
            @action={{this.start}}
            @icon="pencil"
            @label="discourse_apim.notes.add"
          />
        </div>
      {{/if}}

      {{#if this.notes}}
        <ul class="apim-notes__list">
          {{#each this.notes key="id" as |note|}}
            <li class="apim-notes__note">
              <ApimNote @note={{note}} />
              {{#if note.can_remove}}
                <DButton
                  class="btn-flat btn-small"
                  @action={{fn this.remove note}}
                  @ariaLabel="discourse_apim.notes.remove"
                  @icon="trash-can"
                  @title="discourse_apim.notes.remove"
                />
              {{/if}}
            </li>
          {{/each}}
        </ul>
      {{/if}}
    </div>
  </template>
}
