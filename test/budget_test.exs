defmodule Beats.BudgetTest do
  use ExUnit.Case, async: true
  alias Beats.Budget

  test "hot rooms cannot consume the entire write budget; buckets expire" do
    full =
      for id <- 1..3, reduce: %Budget{} do
        acc ->
          next =
            for _ <- 1..40, reduce: acc do
              current ->
                {:ok, updated} = Budget.admit(current, id, false, 3, 0)
                updated
            end

          assert :limited = Budget.admit(next, id, false, 3, 0)
          next
      end

    assert :limited = Budget.admit(full, 4, false, 4, 0)
    assert {:ok, %{writes: 1, per_room: %{1 => 1}}} = Budget.admit(full, 1, false, 4, 1)
  end

  test "creating rooms is bounded independently and never evicts an existing loop" do
    budget =
      for id <- 1..4, reduce: %Budget{} do
        acc ->
          {:ok, updated} = Budget.admit(acc, id, true, id - 1, 0)
          updated
      end

    assert :limited = Budget.admit(budget, 5, true, 4, 0)
    assert :full = Budget.admit(budget, 9_000, true, 8192, 1)
    assert {:ok, _} = Budget.admit(budget, 42, false, 8192, 1)
  end
end
