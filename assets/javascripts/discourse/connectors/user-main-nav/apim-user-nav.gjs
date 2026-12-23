import Component from "@glimmer/component";
import { LinkTo } from "@ember/routing";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { t } from "../../lib/apim.js";

export default class ApimUserNav extends Component {
  static shouldRender({ model }, { currentUser, site }) {
    return (
      site.apim_configured &&
      currentUser &&
      (currentUser.admin || currentUser.id === model.id)
    );
  }

  // .gjs connectors don't get the outlet's <li>
  <template>
    <li class="user-nav__apim">
      <LinkTo @route="user.apim">
        {{dIcon "key"}}
        <span>{{t "title"}}</span>
      </LinkTo>
    </li>
  </template>
}
