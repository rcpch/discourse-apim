import ApimUsageReport from "../components/apim/usage-report.gjs";

export default <template>
  <ApimUsageReport
    @data={{@controller.model}}
    @onChoosePeriod={{@controller.choosePeriod}}
  />
</template>
