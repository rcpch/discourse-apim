import Component from "@glimmer/component";
import { modifier } from "ember-modifier";
import { getCSSColors } from "discourse/lib/css-color";
import loadChartJS from "discourse/lib/load-chart-js";
import { prefersReducedMotion } from "discourse/lib/utilities";
import { formatDate, formatNumber, sumDays, t } from "../../lib/apim.js";

// Any more bars than this are too thin to read
const MOST_BARS = 120;

function byWeek(days) {
  const weeks = [];

  // From the end, so the last bar is a whole week
  for (let end = days.length; end > 0; end -= 7) {
    const week = days.slice(Math.max(end - 7, 0), end);

    weeks.unshift({
      date: week[0].date,
      success: week.reduce((sum, day) => sum + day.success, 0),
      rejected: week.reduce((sum, day) => sum + day.rejected, 0),
    });
  }

  return weeks;
}

export default class ApimUsageChart extends Component {
  draw = modifier((canvas, [bars, weekly]) => {
    let chart;
    let gone = false;

    loadChartJS().then((Chart) => {
      if (!gone) {
        chart = new Chart(canvas, this.config(bars, weekly));
      }
    });

    return () => {
      gone = true;
      chart?.destroy();
    };
  });

  get weekly() {
    return this.args.days.length > MOST_BARS;
  }

  get bars() {
    return this.weekly ? byWeek(this.args.days) : this.args.days;
  }

  get description() {
    const { days } = this.args;
    const total = (day) => day.success + day.rejected;
    const busiest = days.reduce((a, b) => (total(b) > total(a) ? b : a));

    return t(this.weekly ? "usage.chart_weekly" : "usage.chart", {
      calls: formatNumber(sumDays(days).calls),
      from: formatDate(days[0].date),
      to: formatDate(days.at(-1).date),
      busiest: formatDate(busiest.date),
      most: formatNumber(total(busiest)),
    });
  }

  // Azure's figures might not go back as far as the chart does
  get startNote() {
    const { days, knownFrom } = this.args;

    return knownFrom > days[0].date
      ? t("usage.known_from", {
          date: formatDate(knownFrom, { year: "numeric" }),
        })
      : null;
  }

  config(bars, weekly) {
    const colors = getCSSColors([
      "--tertiary",
      "--danger",
      "--primary-high",
      "--primary-low",
    ]);
    const text = colors["--primary-high"];
    const series = (label, name, color) => ({
      label,
      data: bars.map((bar) => bar[name]),
      backgroundColor: color,
      maxBarThickness: 28,
      stack: "calls",
    });

    return {
      type: "bar",
      data: {
        labels: bars.map((bar) => formatDate(bar.date, { month: "short" })),
        datasets: [
          series(t("usage.successful"), "success", colors["--tertiary"]),
          series(t("usage.rejected"), "rejected", colors["--danger"]),
        ],
      },
      options: {
        responsive: true,
        maintainAspectRatio: false,
        animation: { duration: prefersReducedMotion() ? 0 : 200 },
        interaction: { mode: "index", intersect: false },
        plugins: {
          legend: {
            position: "bottom",
            align: "start",
            labels: { color: text, boxWidth: 12, boxHeight: 12 },
          },
          tooltip: {
            callbacks: {
              title: ([item]) =>
                weekly
                  ? t("usage.week_of", { date: item.label })
                  : formatDate(bars[item.dataIndex].date),
              label: (item) =>
                `${item.dataset.label}: ${formatNumber(item.parsed.y)}`,
            },
          },
        },
        scales: {
          x: {
            stacked: true,
            grid: { display: false },
            ticks: { color: text, maxRotation: 0, autoSkipPadding: 16 },
          },
          y: {
            stacked: true,
            beginAtZero: true,
            border: { display: false },
            grid: { color: colors["--primary-low"] },
            ticks: {
              color: text,
              precision: 0,
              maxTicksLimit: 5,
              callback: (value) => formatNumber(value),
            },
          },
        },
      },
    };
  }

  <template>
    <div class="apim-chart">
      <canvas
        aria-label={{this.description}}
        role="img"
        {{this.draw this.bars this.weekly}}
      ></canvas>
    </div>
    {{#if this.startNote}}
      <p class="apim-note">{{this.startNote}}</p>
    {{/if}}
  </template>
}
