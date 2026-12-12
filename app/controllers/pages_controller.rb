class PagesController < ApplicationController
  skip_before_action :authenticate_user!, only: [ :home, :mentions_legales, :politique_confidentialite ]

  def home
  end

  def mentions_legales
  end

  def politique_confidentialite
  end
end
