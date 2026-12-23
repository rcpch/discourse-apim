import ApimDashboard from "../components/apim/dashboard.gjs";

export default <template>
  <ApimDashboard
    @data={{@controller.model}}
    @linkedKey={{@controller.key}}
    @onCloseLinked={{@controller.clearKey}}
  />
</template>
